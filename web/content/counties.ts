// The curve-speed formula the calculator, its table and the map popup share. Same formula and rounding as
// ios/RydAR/Screening.swift.
export const FRICTION = { paved: 0.15, unpaved: 0.1 };
const mph = (radius: number, e: number, f: number) => Math.sqrt(Math.max(0, 15 * radius * (e + f)));
export const speedRange = (radiusFeet: number, surface: keyof typeof FRICTION) => {
  const f = FRICTION[surface];
  return [Math.floor(mph(radiusFeet, -0.02, f)), Math.floor(mph(radiusFeet, 0.02, f))];
};
export const speedText = (radiusFeet: number, surface: keyof typeof FRICTION) => speedRange(radiusFeet, surface).join('–') + ' mph';
