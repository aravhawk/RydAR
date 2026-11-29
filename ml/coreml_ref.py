"""Run a Core ML mlProgram package on Linux with PyTorch, no Core ML runtime needed.

The shipped RoadSurface.mlpackage is a plain MIL program (conv, relu, add, linear, softmax and a few
element-wise ops). coremltools can parse it on any OS but cannot run it outside macOS, so this module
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
            if kind in ("mul", "add"):
                x, y = args["x"], args["y"]
                y = torch.as_tensor(y, dtype=torch.float32) if not torch.is_tensor(y) else y.float()
                out = x * y if kind == "mul" else x + y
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
            elif kind == "softmax":
                out = F.softmax(args["x"], dim=int(args["axis"]))
            else:
                raise NotImplementedError(kind)
            env[op.outputs[0].name] = out
        return tuple(env[n] for n in self.output_names)
