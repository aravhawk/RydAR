import assert from "node:assert/strict";
import { test } from "node:test";
import { CURVE_IDS_BY_COUNTY } from "../curve-ids.ts";
import { curveKnown } from "../curveindex.ts";

test("GIS lookups read a county only when first requested and keep its ids local", async (t) => {
  const county = "143";
  const original = Object.getOwnPropertyDescriptor(CURVE_IDS_BY_COUNTY, county);
  assert.ok(original);
  const ids = CURVE_IDS_BY_COUNTY[county].split(",");
  const benton = new Set(CURVE_IDS_BY_COUNTY["007"].split(","));
  const onlyHere = ids.find((id) => !benton.has(id));
  assert.ok(onlyHere);
  let reads = 0;
  Object.defineProperty(CURVE_IDS_BY_COUNTY, county, {
    configurable: true,
    get() {
      reads++;
      return original.value;
    },
  });
  t.after(() => { Object.defineProperty(CURVE_IDS_BY_COUNTY, county, original); });

  assert.equal(await curveKnown("007-2-3"), true);
  assert.equal(await curveKnown(`007-${onlyHere}`), false);
  assert.equal(reads, 0);
  assert.equal(await curveKnown(`143-${onlyHere}`), true);
  assert.equal(await curveKnown(`143-${ids.at(-1)}`), true);
  assert.equal(await curveKnown("143-9999999-9999999"), false);
  assert.equal(reads, 1);
});
