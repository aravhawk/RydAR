"""Run a Core ML mlProgram package on Linux with PyTorch, no Core ML runtime needed.

The shipped RoadSurface.mlpackage is a plain MIL program (conv, relu, add, linear, softmax and a few
element-wise ops); batch_norm, layer_norm, gelu and transpose are there for the ConvNeXt-Atto package. coremltools can parse it on any OS but cannot run it outside macOS, so this module
walks the parsed program and evaluates each op with torch. Weights are the package's fp16 constants
evaluated in fp32, so scores can differ from the Neural Engine by rounding. It exists so the shipped
model can be scored on Linux against the same test sets as the PyTorch checkpoints.

Usage:
    ref = CoreMLRef("ios/RydAR/RoadSurface.mlpackage")
    material, friction, uneven = ref(images_uint8_nchw_float_0_255)   # (N, 3, 224, 224) float tensor
"""

from __future__ import annotations

from pathlib import Path

import torch
import torch.nn.functional as F


class CoreMLRef:
    def __init__(self, package: str | Path) -> None:
        import coremltools as ct
        from coremltools.converters.mil.frontend.milproto import load as milload

        package = Path(package)
        spec = ct.utils.load_spec(str(package))
        weights = package / "Data" / "com.apple.CoreML" / "weights"
        program = milload.load(spec, spec.specificationVersion, str(weights))
        main = program.functions["main"]
        self.input_name = list(main.inputs.keys())[0]
        self.output_names = [v.name for v in main.outputs]
        self.ops = [op for op in main.operations if op.op_type != "const"]
        self.consts = {}
        for op in main.operations:
            if op.op_type == "const":
                self.consts[op.outputs[0].name] = torch.from_numpy(op.outputs[0].val.copy()) if hasattr(op.outputs[0].val, "copy") and getattr(op.outputs[0].val, "ndim", 0) > 0 else op.outputs[0].val

    def _value(self, var, env):
        if var.name in env:
            return env[var.name]
        value = var.val
        if value is None:
            raise KeyError(var.name)
        if hasattr(value, "ndim") and value.ndim > 0:
            return torch.from_numpy(value.astype("float32") if value.dtype.kind == "f" else value.copy())
        return value

    @torch.no_grad()
    def __call__(self, image: torch.Tensor) -> tuple[torch.Tensor, ...]:
        env = {self.input_name: image.float()}
        for op in self.ops:
            kind = op.op_type
            args = {k: self._value(v, env) for k, v in op.inputs.items() if v is not None}
            if kind in ("mul", "add", "sub", "real_div"):
                x, y = args["x"], args["y"]
                y = torch.as_tensor(y, dtype=torch.float32) if not torch.is_tensor(y) else y.float()
                out = {"mul": lambda: x * y, "add": lambda: x + y, "sub": lambda: x - y, "real_div": lambda: x / y}[kind]()
            elif kind == "cast":
                out = args["x"].float()
            elif kind == "conv":
                x, w, b = args["x"], args["weight"].float(), args.get("bias")
                strides = tuple(int(s) for s in args["strides"])
                dil = tuple(int(s) for s in args["dilations"])
                groups = int(args["groups"])
                pad_type = args["pad_type"]
                if pad_type == "custom":
                    p = [int(v) for v in args["pad"]]
                    x = F.pad(x, (p[2], p[3], p[0], p[1]))
                elif pad_type == "same":
                    raise NotImplementedError("same padding")
                out = F.conv2d(x, w, b.float() if b is not None else None, strides, 0, dil, groups)
            elif kind == "relu":
                out = F.relu(args["x"])
            elif kind == "thresholded_relu":
                x = args["x"]
                out = torch.where(x > float(args["alpha"]), x, torch.zeros_like(x))
            elif kind == "sigmoid_hard":
                out = torch.clamp(float(args["alpha"]) * args["x"] + float(args["beta"]), 0.0, 1.0)
            elif kind == "reduce_mean":
                out = args["x"].mean(dim=tuple(int(a) for a in args["axes"]), keepdim=bool(args.get("keep_dims", False)))
            elif kind == "reshape":
                out = args["x"].reshape([-1] + [int(s) for s in args["shape"]][1:])
            elif kind == "linear":
                out = F.linear(args["x"], args["weight"].float(), args["bias"].float() if args.get("bias") is not None else None)
            elif kind == "batch_norm":
                x, shape = args["x"], (1, -1, 1, 1)
                inv = torch.rsqrt(args["variance"].float() + float(args["epsilon"]))
                gamma = args["gamma"].float() if args.get("gamma") is not None else torch.ones_like(inv)
                beta = args["beta"].float() if args.get("beta") is not None else torch.zeros_like(inv)
                out = (x - args["mean"].float().view(shape)) * (inv * gamma).view(shape) + beta.view(shape)
            elif kind == "layer_norm":
                axes = tuple(int(a) for a in args["axes"])
                x = args["x"]
                mean = x.mean(dim=axes, keepdim=True)
                var = ((x - mean) ** 2).mean(dim=axes, keepdim=True)
                out = (x - mean) * torch.rsqrt(var + float(args["epsilon"]))
                if args.get("gamma") is not None:
                    out = out * args["gamma"].float()
                if args.get("beta") is not None:
                    out = out + args["beta"].float()
            elif kind == "sigmoid":
                out = torch.sigmoid(args["x"])
            elif kind == "gelu":
                mode = str(args.get("mode", "EXACT"))
                out = F.gelu(args["x"], approximate="tanh" if mode == "TANH_APPROXIMATION" else "none")
            elif kind == "transpose":
                out = args["x"].permute(*[int(a) for a in args["perm"]])
            elif kind == "softmax":
                out = F.softmax(args["x"], dim=int(args["axis"]))
            else:
                raise NotImplementedError(kind)
            env[op.outputs[0].name] = out
        return tuple(env[n] for n in self.output_names)
