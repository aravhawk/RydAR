## Summary (round 1 + spot checks, 2026-11-29)

Every jurisdiction has a verified statewide candidate (HTTP 200 on 2026-11-29) except that New York's RIS layer answers metadata but timed out (HTTP 503 "Wait timeout") on every query during the session, so its numbers are unmeasured.

### Where no AR-level (tier A) source exists, and why

| State | Why it is B |
| --- | --- |
| AL | ALDOT EGIS inventory routes cover county/local roads but carry no surface field. |
| AZ | ADOT TravelSurfaceType event covers only about half of the All Roads Network mileage. |
| CA | Caltrans All Roads is TIGER-derived and has no surface field. |
| FL | FDOT Unified LRS mixes TIGER, OSM and county sources; GENSURFACE is on 17% of features. |
| GA | GDOT route network and Road Inventory GDB cover all roads but contain no surface item. |
| HI | Only per-county centerlines with different schemas; no surface. |
| MD | MDOT SHA centerline covers all public roads; no public surface attribute for local roads. |
| MN | MnDOT says local surface was "populated from regional default values"; LRS geometry is coarse (78 m median vertex spacing). |
| MS | MDOT LRM centerlines (MARIS) have no surface. |
| MO | MoDOT TMS SURFACE_TYPE is coded on about 17% of county-road miles. |
| NE | PSC 911 centerlines have no surface; NDOT's surface layer needs a login token. |
| NV | NDOT SurfaceType event has a current value on only 581 routes. |
| NM | NMDOT HPMS/ARNOLD network; SurfaceType is 94% null on local roads. |
| NY | Provisional: NYSDOT RIS has Pavement_Type but local coverage could not be measured (503s). Could become A. |
| OR | ODOT OR-Trans all public roads, no surface. |
| RI | RIGIS E-911 centerlines, no surface (the retired 2016 RIDOT roads layer had SURFACE). |
| SC | SCDOT other-roads layer, no surface. |
| TN | TDOT Road_Segment covers all owners, no surface. |
| TX | SRF_TYPE is empty on every county road and city street; TxDOT terms forbid commercial use and third-party redistribution without consent. |
| WA | WSDOT local agency public road data is still "under development"; no local surface. |
| WY | WYDOT roadway-names shapefile, no surface. |

### Tier A with caveats a consumer must read

- IL: shapefile metadata forbids redistribution without IDOT permission, conflicting with the CC BY-SA label on IDOT's ArcGIS Online copies. Clear before shipping.
- OK: terms say "authorized reference purposes only. NOT FOR OFFICIAL USE". Clear before shipping.
- WI: the WisDOT layer is a "non-production" flood-damage-assessment export dated 04/27/26; the URL may change.
- DC: SURFACE_TYPE is empty on 58% of blocks (every public street is paved). NJ: SURFACETYP is 97.8% "Improved", which looks like a default. UT: DOT_SRFTYP is on about 66% of local roads. NC: SrfcType is on 56% of non-system local miles. CT and VA need joins or a lane-to-segment collapse (see rows).

### Curve inventories with real per-curve geometry (spot-checked by the parent, 2026-11-29)

| State | Layer | Features | Curve fields |
| --- | --- | --- | --- |
| IA | [RAMS Pathway 2018-2019 asset collection](https://gis.iowadot.gov/agshost/rest/services/RAMS/Pathway_2018_2019_Asset_Collection/MapServer/0) | 129,436 | Radius_Feet, Degree_Curve, Central_Angle, Average_Cross_Slope, Max_Cross_Slope |
| KY | [Horizontal_Curves_Public](https://services2.arcgis.com/CcI36Pduqd0OR4W9/arcgis/rest/services/Horizontal_Curves_Public/FeatureServer/85) | 231,889 | CURVEDEG, CURVECLS, CURVEDIR |
| MO | [SDZCrashToolV2 layer 8](https://mapping.modot.org/arcgis/rest/services/BusinessInt/SDZCrashToolV2/MapServer/8) | 392,293 | RADIUS |
| TX | [Curves_Experimental](https://services.arcgis.com/KTcxiTD9dsQw4r7Z/arcgis/rest/services/Curves_Experimental/FeatureServer/0) | 126,088 | EST_CURVE_DEGREE, HPMS_CURVE_CLASS (state roads; TxDOT licence restrictions apply) |
| VA | [Horizontal_Curve_Dataset_ODU](https://services.arcgis.com/p5v98VHDX9Atv3l7/arcgis/rest/services/Horizontal_Curve_Dataset_ODU/FeatureServer/0) | 664,526 | Radius, Angle, length |

AZ, CT, ID, NV and NM publish only HPMS curve classes A-F, and LA lists a curves layer that returns errors. Everywhere else: none found (each row's curve_inventory.where_looked says where we looked).

Reproduce the spot check: `curl -s "<layer>/query?where=1%3D1&returnCountOnly=true&f=json"` and `curl -s "<layer>?f=json"` for the field list.
