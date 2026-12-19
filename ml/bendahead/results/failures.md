# BendAhead failure analysis: both sealed cities

Slowdown passes: 4774. Model top-10% bends with no observed slowdown: 493 of 897.

| Slowdown passes | Count |
|---|---:|
| caught by model only | 404 |
| caught by fixed rule only | 392 |
| missed by both | 3814 |

## Slices (meta fields the model never sees)

Miss lift = share of model misses in the slice / share of all slowdowns in the slice. Above 1 means the model misses this slice more than its size predicts.

| Slice | Passes | Slowdown rate | AUROC model | AUROC fixed | AUROC ablation | Where MAE model (m) | Where MAE fixed (m) | Miss lift |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| apex in intersection | 15258 | 0.273 | 0.558 | 0.536 | 0.564 | 9.4 | 9.6 | 0.99 |
| not in intersection | 3154 | 0.195 | 0.596 | 0.503 | 0.578 | 10.0 | 10.0 | 1.06 |
| came to a stop (<0.5 m/s) | 766 | 0.222 | 0.577 | 0.591 | 0.577 | 9.3 | 9.4 | 0.97 |
| lead vehicle >50% of approach | 6958 | 0.251 | 0.558 | 0.541 | 0.550 | 10.1 | 10.2 | 1.03 |
| no lead vehicle | 7332 | 0.236 | 0.596 | 0.565 | 0.599 | 9.1 | 9.2 | 0.99 |
| reversal (S-bend) after | 1190 | 0.259 | 0.519 | 0.461 | 0.539 | 10.2 | 10.3 | 0.98 |
| junction guessed in path | 8841 | 0.311 | 0.572 | 0.570 | 0.564 | 9.3 | 9.5 | 1.02 |
| road known <40 m after entry | 1942 | 0.152 | 0.539 | 0.484 | 0.514 | 10.9 | 11.1 | 1.02 |
| road known <80 m before entry | 1341 | 0.248 | 0.560 | 0.531 | 0.592 | 9.7 | 9.6 | 0.96 |
| min radius <20 m | 14063 | 0.272 | 0.552 | 0.533 | 0.552 | 9.4 | 9.6 | 0.98 |
| min radius 20-50 m | 2732 | 0.276 | 0.599 | 0.528 | 0.581 | 9.6 | 9.7 | 1.05 |
| min radius 50-100 m | 1617 | 0.118 | 0.480 | 0.407 | 0.548 | 9.5 | 9.4 | 1.11 |
| turn <45 deg | 2852 | 0.192 | 0.553 | 0.417 | 0.574 | 9.5 | 9.7 | 1.07 |
| turn 45-90 deg | 10103 | 0.284 | 0.562 | 0.541 | 0.561 | 9.4 | 9.5 | 1.05 |
| turn >=90 deg | 5457 | 0.248 | 0.583 | 0.576 | 0.582 | 9.7 | 9.8 | 0.87 |
| approach speed <5 m/s | 2807 | 0.177 | 0.584 | 0.601 | 0.556 | 11.3 | 11.7 | 1.00 |
| approach speed 5-10 m/s | 7391 | 0.259 | 0.572 | 0.532 | 0.572 | 9.7 | 10.0 | 1.01 |
| approach speed >=10 m/s | 8214 | 0.288 | 0.578 | 0.547 | 0.584 | 8.9 | 8.9 | 1.00 |

## Slowdowns the model ranked lowest

```json
{"example_id": "99fe8075-054c-4275-abd5-232b104b9074:AV:197152433:156", "bend_key": "washington-dc:197152433", "model": 0.0562, "fixed": 2.398, "drop_mps": 4.69, "min_radius_m": 87.3718, "deflection_deg": 15.2852, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.88}
{"example_id": "8f011842-f980-4cd8-a82d-6f1c286731cf:12575:216120273:119", "bend_key": "washington-dc:216120273", "model": 0.0581, "fixed": 3.42, "drop_mps": 4.401, "min_radius_m": 88.4861, "deflection_deg": 26.7522, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.14}
{"example_id": "0b448db5-b2dc-4072-989e-842dbc2d9463:8982:358037927:147", "bend_key": "pittsburgh:358037927", "model": 0.0611, "fixed": 2.042, "drop_mps": 6.618, "min_radius_m": 42.0596, "deflection_deg": 16.8086, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 9.12}
{"example_id": "1f2b05ab-821d-4dd8-b1c0-04a832b520c2:17146:403534331:130", "bend_key": "pittsburgh:403534331", "model": 0.0644, "fixed": 2.044, "drop_mps": 3.961, "min_radius_m": 46.7496, "deflection_deg": 15.0125, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 15.02}
{"example_id": "3c8ae3b3-85d5-4566-8e5a-5d0614856862:AV:403539745:147", "bend_key": "pittsburgh:403539745", "model": 0.0698, "fixed": 2.135, "drop_mps": 4.737, "min_radius_m": 42.6922, "deflection_deg": 17.1852, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.58}
{"example_id": "e6d8051f-985f-4fe5-881b-c58efa5969f9:AV:403539745:147", "bend_key": "pittsburgh:403539745", "model": 0.0698, "fixed": 2.135, "drop_mps": 4.737, "min_radius_m": 42.6922, "deflection_deg": 17.1852, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.58}
{"example_id": "f86b7b05-376f-4160-8d9f-42d893c175c9:AV:358037927:147", "bend_key": "pittsburgh:358037927", "model": 0.0704, "fixed": 2.042, "drop_mps": 6.181, "min_radius_m": 42.0596, "deflection_deg": 16.8086, "in_intersection": false, "stopped": false, "lead_frac": 0.986, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 3.55}
{"example_id": "2d661284-1f06-4b39-b5dd-053f679add8d:AV:216130261:125", "bend_key": "washington-dc:216130261", "model": 0.0705, "fixed": 3.492, "drop_mps": 5.326, "min_radius_m": 82.2878, "deflection_deg": 25.2395, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 7.72}
{"example_id": "29b66613-87f4-45a4-8258-0f33e13d4259:AV:358025869:76", "bend_key": "pittsburgh:358025869", "model": 0.0788, "fixed": 2.205, "drop_mps": 6.208, "min_radius_m": 68.9013, "deflection_deg": 16.8806, "in_intersection": false, "stopped": false, "lead_frac": 0.206, "reversal_after": true, "forks_guessed": 1, "v_start_mps": 7.06}
{"example_id": "43a317ad-92a0-4366-a474-e7b422d64785:34755:199254155:223", "bend_key": "pittsburgh:199254155", "model": 0.0862, "fixed": 2.033, "drop_mps": 6.848, "min_radius_m": 47.2574, "deflection_deg": 17.0258, "in_intersection": false, "stopped": false, "lead_frac": 0.62, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 14.47}
{"example_id": "bd528c8d-b5a2-4fb8-a8ec-c6a0b4eeeec3:50259:199263094:94", "bend_key": "pittsburgh:199263094", "model": 0.0886, "fixed": 2.64, "drop_mps": 3.412, "min_radius_m": 77.6827, "deflection_deg": 18.4122, "in_intersection": true, "stopped": false, "lead_frac": 0.911, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 5.52}
{"example_id": "5b208269-ad19-468e-9933-e20eca56265a:9795:358019023:55", "bend_key": "pittsburgh:358019023", "model": 0.0892, "fixed": 2.881, "drop_mps": 3.541, "min_radius_m": 53.887, "deflection_deg": 16.9685, "in_intersection": false, "stopped": false, "lead_frac": 0.333, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.93}
{"example_id": "056d2bd7-b884-48ad-9aa7-5438c8ef300f:AV:364760815:146", "bend_key": "washington-dc:364760815", "model": 0.0916, "fixed": 1.732, "drop_mps": 9.321, "min_radius_m": 63.8836, "deflection_deg": 15.2161, "in_intersection": false, "stopped": false, "lead_frac": 0.036, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.32}
{"example_id": "0590fd46-b118-43cf-a84b-d96f83348616:24243:364807535:118", "bend_key": "washington-dc:364807535", "model": 0.0935, "fixed": 2.673, "drop_mps": 4.585, "min_radius_m": 62.1387, "deflection_deg": 15.2541, "in_intersection": true, "stopped": false, "lead_frac": 0.493, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.34}
{"example_id": "792c50bc-fb56-49d8-b6bc-3ba82889304d:24243:364807535:118", "bend_key": "washington-dc:364807535", "model": 0.0935, "fixed": 2.673, "drop_mps": 4.585, "min_radius_m": 62.1387, "deflection_deg": 15.2541, "in_intersection": true, "stopped": false, "lead_frac": 0.493, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.34}
```

## Non-slowdowns the model ranked highest

```json
{"example_id": "a9688ce4-691b-4416-92fe-95de01eaa3b0:240822:415077944:106", "bend_key": "washington-dc:415077944", "model": 0.8699, "fixed": 4.673, "drop_mps": 1.997, "min_radius_m": 15.7081, "deflection_deg": 88.7793, "in_intersection": true, "stopped": false, "lead_frac": 0.231, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.72}
{"example_id": "6841418c-688c-4903-a683-e4f1b8c21d63:AV:415023111:142", "bend_key": "washington-dc:415023111", "model": 0.8379, "fixed": 4.594, "drop_mps": 2.672, "min_radius_m": 13.1019, "deflection_deg": 92.4197, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.95}
{"example_id": "58811662-a29b-44ee-aace-2156e023e168:9359:236021764:111", "bend_key": "pittsburgh:236021764", "model": 0.8351, "fixed": 5.106, "drop_mps": 0.612, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": true, "lead_frac": 0.886, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 0.0}
{"example_id": "942ba552-a0bc-42be-80de-571b61a69327:14456:239898863:111", "bend_key": "pittsburgh:239898863", "model": 0.8351, "fixed": 5.106, "drop_mps": 2.855, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.46}
{"example_id": "fcea5484-023d-4ff1-8230-f2b76492cea2:11202:239898863:111", "bend_key": "pittsburgh:239898863", "model": 0.835, "fixed": 5.106, "drop_mps": 1.112, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": false, "lead_frac": 0.94, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.23}
{"example_id": "259603a3-710e-4932-b311-eb70af0a48f7:32576:400454388:111", "bend_key": "pittsburgh:400454388", "model": 0.8345, "fixed": 5.104, "drop_mps": 0.032, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.793, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.95}
{"example_id": "8a11a918-ffa1-460a-9cef-b05515ce1501:32576:400454388:111", "bend_key": "pittsburgh:400454388", "model": 0.8345, "fixed": 5.104, "drop_mps": 0.032, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.793, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.95}
{"example_id": "b236db86-b508-4136-9c69-cfc7b4dee632:40160:403539678:111", "bend_key": "pittsburgh:403539678", "model": 0.8329, "fixed": 5.104, "drop_mps": 0.501, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.321, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.5}
{"example_id": "e99f0734-8270-4ed1-85ac-3b554ed9e847:AV:228816367:188", "bend_key": "pittsburgh:228816367", "model": 0.8264, "fixed": 5.156, "drop_mps": 0.715, "min_radius_m": 9.2206, "deflection_deg": 137.5453, "in_intersection": true, "stopped": false, "lead_frac": 0.25, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 10.92}
{"example_id": "f718c139-4fc5-40f4-af6c-e3f9b12698bd:132810:239898863:188", "bend_key": "pittsburgh:239898863", "model": 0.8263, "fixed": 5.156, "drop_mps": 0.038, "min_radius_m": 9.2206, "deflection_deg": 137.5468, "in_intersection": true, "stopped": false, "lead_frac": 0.092, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 3.97}
{"example_id": "25c45454-b188-4c2e-bbaf-7c2cd1700176:154682:295387037:84", "bend_key": "washington-dc:295387037", "model": 0.8233, "fixed": 4.55, "drop_mps": 0.375, "min_radius_m": 17.7602, "deflection_deg": 78.3608, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.04}
{"example_id": "22bfa8f3-45dd-45a1-83c1-01b00c44b62c:38091:216077833:76", "bend_key": "washington-dc:216077833", "model": 0.82, "fixed": 4.503, "drop_mps": 1.734, "min_radius_m": 17.7227, "deflection_deg": 77.9763, "in_intersection": true, "stopped": false, "lead_frac": 0.859, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.87}
{"example_id": "6762d873-30bf-453c-ba2b-8cf440731644:79551:197050502:164", "bend_key": "pittsburgh:197050502", "model": 0.8078, "fixed": 4.159, "drop_mps": 2.486, "min_radius_m": 11.3943, "deflection_deg": 94.8246, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 6.42}
{"example_id": "eba53911-236d-4944-baeb-6bbc41a7f628:42714:358036265:60", "bend_key": "pittsburgh:358036265", "model": 0.8051, "fixed": 4.572, "drop_mps": 1.976, "min_radius_m": 18.2429, "deflection_deg": 85.3357, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.22}
{"example_id": "1b26d63f-9dc1-4ef8-9ac5-7bf4e508d7a0:77999:216077833:123", "bend_key": "washington-dc:216077833", "model": 0.7975, "fixed": 4.497, "drop_mps": 1.476, "min_radius_m": 17.82, "deflection_deg": 77.9837, "in_intersection": true, "stopped": false, "lead_frac": 0.02, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.52}
```

## Slowdowns the fixed rule caught and the model did not

```json
{"example_id": "e562bdee-772f-4322-a128-0382cc95ea29:AV:236014334:216", "bend_key": "pittsburgh:236014334", "model": 0.1054, "fixed": 4.408, "drop_mps": 5.761, "min_radius_m": 40.977, "deflection_deg": 54.1419, "in_intersection": false, "stopped": false, "lead_frac": 0.424, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 10.78}
{"example_id": "c454954d-d2f1-4d3e-b92c-8cdc58fdfbc8:AV:293177958:120", "bend_key": "pittsburgh:293177958", "model": 0.1176, "fixed": 4.943, "drop_mps": 5.771, "min_radius_m": 42.288, "deflection_deg": 71.1338, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.35}
{"example_id": "0150e38a-e64f-48f6-941b-637776a53124:170484:239022887:103", "bend_key": "washington-dc:239022887", "model": 0.1222, "fixed": 5.991, "drop_mps": 4.277, "min_radius_m": 17.2359, "deflection_deg": 112.2707, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.52}
{"example_id": "72ac2714-252d-4ae5-b594-062b6aa440a5:28105:216078079:93", "bend_key": "washington-dc:216078079", "model": 0.1297, "fixed": 4.991, "drop_mps": 3.361, "min_radius_m": 36.2412, "deflection_deg": 72.7662, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.66}
{"example_id": "3682428f-709b-4040-b7a5-3dbde54ae82a:70096:239023093:119", "bend_key": "washington-dc:239023093", "model": 0.1334, "fixed": 4.987, "drop_mps": 4.517, "min_radius_m": 17.7506, "deflection_deg": 88.4379, "in_intersection": true, "stopped": false, "lead_frac": 0.024, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.54}
{"example_id": "d9b835d3-a2a6-47e6-a773-394a963cb3bf:77706:239022956:103", "bend_key": "washington-dc:239022956", "model": 0.1386, "fixed": 4.925, "drop_mps": 4.164, "min_radius_m": 18.1612, "deflection_deg": 87.6654, "in_intersection": true, "stopped": false, "lead_frac": 0.825, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.6}
{"example_id": "317c3185-3fd3-49d9-857e-08387402fc0c:108034:197116411:151", "bend_key": "washington-dc:197116411", "model": 0.1387, "fixed": 4.925, "drop_mps": 5.732, "min_radius_m": 18.1561, "deflection_deg": 87.6787, "in_intersection": true, "stopped": false, "lead_frac": 0.313, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.4}
{"example_id": "f1175967-0a84-46ae-9f59-f5bc815ca80f:32493:364737896:151", "bend_key": "washington-dc:364737896", "model": 0.1388, "fixed": 4.929, "drop_mps": 4.694, "min_radius_m": 18.0916, "deflection_deg": 87.7059, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.0}
{"example_id": "3e6abe0a-a9eb-4dc2-81f4-1447eecf0494:57601:197116411:122", "bend_key": "washington-dc:197116411", "model": 0.1395, "fixed": 4.932, "drop_mps": 3.136, "min_radius_m": 18.0305, "deflection_deg": 87.6806, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.56}
{"example_id": "0767b532-aa77-4383-a154-203e0b37eeb6:17665:414996223:122", "bend_key": "washington-dc:414996223", "model": 0.1401, "fixed": 4.934, "drop_mps": 5.573, "min_radius_m": 17.9885, "deflection_deg": 87.6826, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.7}
{"example_id": "7e5158fb-c440-470c-a564-7bd0aab5564f:85294:190433989:107", "bend_key": "washington-dc:190433989", "model": 0.1403, "fixed": 4.952, "drop_mps": 4.387, "min_radius_m": 17.6663, "deflection_deg": 88.0777, "in_intersection": true, "stopped": false, "lead_frac": 0.183, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.79}
{"example_id": "ac21449a-58c0-4d70-bef9-5a429daf6827:14454:239023093:107", "bend_key": "washington-dc:239023093", "model": 0.1403, "fixed": 4.948, "drop_mps": 7.241, "min_radius_m": 17.7506, "deflection_deg": 88.0675, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.99}
{"example_id": "3e6abe0a-a9eb-4dc2-81f4-1447eecf0494:58533:197116423:120", "bend_key": "washington-dc:197116423", "model": 0.1409, "fixed": 4.952, "drop_mps": 6.673, "min_radius_m": 17.6663, "deflection_deg": 88.0609, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.64}
{"example_id": "24292cc6-f6a5-4b0d-86e9-6d15b905c452:269511:438757382:105", "bend_key": "washington-dc:438757382", "model": 0.1424, "fixed": 4.97, "drop_mps": 7.749, "min_radius_m": 18.0564, "deflection_deg": 88.5056, "in_intersection": true, "stopped": true, "lead_frac": 0.7, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.8}
{"example_id": "6da47331-085e-4c5d-9314-5dcba3e82819:AV:443535957:105", "bend_key": "washington-dc:443535957", "model": 0.1424, "fixed": 4.97, "drop_mps": 6.658, "min_radius_m": 18.0564, "deflection_deg": 88.5056, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.42}
```

# Failure analysis: pittsburgh

Slowdown passes: 3169. Model top-10% bends with no observed slowdown: 318 of 584.

| Slowdown passes | Count |
|---|---:|
| caught by model only | 254 |
| caught by fixed rule only | 247 |
| missed by both | 2549 |

## Slices (meta fields the model never sees)

Miss lift = share of model misses in the slice / share of all slowdowns in the slice. Above 1 means the model misses this slice more than its size predicts.

| Slice | Passes | Slowdown rate | AUROC model | AUROC fixed | AUROC ablation | Where MAE model (m) | Where MAE fixed (m) | Miss lift |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| apex in intersection | 10146 | 0.270 | 0.565 | 0.541 | 0.573 | 9.2 | 9.4 | 0.99 |
| not in intersection | 2216 | 0.193 | 0.610 | 0.519 | 0.582 | 9.8 | 9.8 | 1.06 |
| came to a stop (<0.5 m/s) | 488 | 0.230 | 0.541 | 0.577 | 0.560 | 8.8 | 9.0 | 0.98 |
| lead vehicle >50% of approach | 4580 | 0.249 | 0.560 | 0.529 | 0.551 | 9.9 | 9.9 | 1.04 |
| no lead vehicle | 5078 | 0.232 | 0.597 | 0.579 | 0.599 | 8.8 | 9.0 | 0.99 |
| reversal (S-bend) after | 893 | 0.264 | 0.519 | 0.434 | 0.549 | 10.1 | 10.2 | 0.95 |
| junction guessed in path | 6569 | 0.303 | 0.564 | 0.573 | 0.564 | 9.2 | 9.4 | 1.02 |
| road known <40 m after entry | 1353 | 0.143 | 0.526 | 0.460 | 0.505 | 11.2 | 11.6 | 1.03 |
| road known <80 m before entry | 842 | 0.247 | 0.579 | 0.554 | 0.601 | 9.7 | 9.7 | 0.95 |
| min radius <20 m | 9782 | 0.265 | 0.567 | 0.550 | 0.567 | 9.4 | 9.6 | 0.99 |
| min radius 20-50 m | 1587 | 0.287 | 0.605 | 0.514 | 0.579 | 8.8 | 9.0 | 1.05 |
| min radius 50-100 m | 993 | 0.119 | 0.531 | 0.432 | 0.556 | 8.6 | 8.4 | 1.11 |
| turn <45 deg | 1761 | 0.203 | 0.598 | 0.415 | 0.605 | 8.8 | 9.0 | 1.06 |
| turn 45-90 deg | 6971 | 0.270 | 0.565 | 0.552 | 0.577 | 9.1 | 9.2 | 1.06 |
| turn >=90 deg | 3630 | 0.256 | 0.596 | 0.591 | 0.577 | 9.8 | 10.0 | 0.86 |
| approach speed <5 m/s | 1828 | 0.178 | 0.570 | 0.599 | 0.546 | 10.7 | 11.1 | 0.99 |
| approach speed 5-10 m/s | 4875 | 0.255 | 0.575 | 0.536 | 0.575 | 9.5 | 9.7 | 1.00 |
| approach speed >=10 m/s | 5659 | 0.283 | 0.597 | 0.562 | 0.601 | 8.9 | 8.9 | 1.00 |

## Slowdowns the model ranked lowest

```json
{"example_id": "0b448db5-b2dc-4072-989e-842dbc2d9463:8982:358037927:147", "bend_key": "pittsburgh:358037927", "model": 0.0611, "fixed": 2.042, "drop_mps": 6.618, "min_radius_m": 42.0596, "deflection_deg": 16.8086, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 9.12}
{"example_id": "1f2b05ab-821d-4dd8-b1c0-04a832b520c2:17146:403534331:130", "bend_key": "pittsburgh:403534331", "model": 0.0644, "fixed": 2.044, "drop_mps": 3.961, "min_radius_m": 46.7496, "deflection_deg": 15.0125, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 15.02}
{"example_id": "3c8ae3b3-85d5-4566-8e5a-5d0614856862:AV:403539745:147", "bend_key": "pittsburgh:403539745", "model": 0.0698, "fixed": 2.135, "drop_mps": 4.737, "min_radius_m": 42.6922, "deflection_deg": 17.1852, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.58}
{"example_id": "e6d8051f-985f-4fe5-881b-c58efa5969f9:AV:403539745:147", "bend_key": "pittsburgh:403539745", "model": 0.0698, "fixed": 2.135, "drop_mps": 4.737, "min_radius_m": 42.6922, "deflection_deg": 17.1852, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.58}
{"example_id": "f86b7b05-376f-4160-8d9f-42d893c175c9:AV:358037927:147", "bend_key": "pittsburgh:358037927", "model": 0.0704, "fixed": 2.042, "drop_mps": 6.181, "min_radius_m": 42.0596, "deflection_deg": 16.8086, "in_intersection": false, "stopped": false, "lead_frac": 0.986, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 3.55}
{"example_id": "29b66613-87f4-45a4-8258-0f33e13d4259:AV:358025869:76", "bend_key": "pittsburgh:358025869", "model": 0.0788, "fixed": 2.205, "drop_mps": 6.208, "min_radius_m": 68.9013, "deflection_deg": 16.8806, "in_intersection": false, "stopped": false, "lead_frac": 0.206, "reversal_after": true, "forks_guessed": 1, "v_start_mps": 7.06}
{"example_id": "43a317ad-92a0-4366-a474-e7b422d64785:34755:199254155:223", "bend_key": "pittsburgh:199254155", "model": 0.0862, "fixed": 2.033, "drop_mps": 6.848, "min_radius_m": 47.2574, "deflection_deg": 17.0258, "in_intersection": false, "stopped": false, "lead_frac": 0.62, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 14.47}
{"example_id": "bd528c8d-b5a2-4fb8-a8ec-c6a0b4eeeec3:50259:199263094:94", "bend_key": "pittsburgh:199263094", "model": 0.0886, "fixed": 2.64, "drop_mps": 3.412, "min_radius_m": 77.6827, "deflection_deg": 18.4122, "in_intersection": true, "stopped": false, "lead_frac": 0.911, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 5.52}
{"example_id": "5b208269-ad19-468e-9933-e20eca56265a:9795:358019023:55", "bend_key": "pittsburgh:358019023", "model": 0.0892, "fixed": 2.881, "drop_mps": 3.541, "min_radius_m": 53.887, "deflection_deg": 16.9685, "in_intersection": false, "stopped": false, "lead_frac": 0.333, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.93}
{"example_id": "3cef7b02-8d6f-4aa9-afbe-7a6ff6e626e1:58722:358018950:130", "bend_key": "pittsburgh:358018950", "model": 0.0991, "fixed": 2.734, "drop_mps": 3.81, "min_radius_m": 62.4372, "deflection_deg": 19.9283, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.66}
{"example_id": "06a4b52a-ff3f-4e96-b471-129ff1dec731:89440:403520841:212", "bend_key": "pittsburgh:403520841", "model": 0.0998, "fixed": 2.662, "drop_mps": 3.38, "min_radius_m": 67.0737, "deflection_deg": 19.7007, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.48}
{"example_id": "100bef4e-32a6-45ec-b624-a05e07ce5df6:55602:416886336:212", "bend_key": "pittsburgh:416886336", "model": 0.0998, "fixed": 2.662, "drop_mps": 3.093, "min_radius_m": 67.0737, "deflection_deg": 19.7007, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 12.44}
{"example_id": "31d2afa4-01f2-4fc9-97e7-df8e561ef0e1:89440:403520841:212", "bend_key": "pittsburgh:403520841", "model": 0.0998, "fixed": 2.662, "drop_mps": 3.38, "min_radius_m": 67.0737, "deflection_deg": 19.7007, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.48}
{"example_id": "7f84c5f7-4478-46dd-abaa-f92f75d3ea85:6191:358019023:212", "bend_key": "pittsburgh:358019023", "model": 0.1004, "fixed": 2.779, "drop_mps": 7.779, "min_radius_m": 55.876, "deflection_deg": 16.5571, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 16.32}
{"example_id": "1acd7060-e38b-4845-8657-4084a6a0104e:6479:358019023:147", "bend_key": "pittsburgh:358019023", "model": 0.1008, "fixed": 2.781, "drop_mps": 5.485, "min_radius_m": 55.7951, "deflection_deg": 16.5639, "in_intersection": false, "stopped": false, "lead_frac": 0.297, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 11.4}
```

## Non-slowdowns the model ranked highest

```json
{"example_id": "58811662-a29b-44ee-aace-2156e023e168:9359:236021764:111", "bend_key": "pittsburgh:236021764", "model": 0.8351, "fixed": 5.106, "drop_mps": 0.612, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": true, "lead_frac": 0.886, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 0.0}
{"example_id": "942ba552-a0bc-42be-80de-571b61a69327:14456:239898863:111", "bend_key": "pittsburgh:239898863", "model": 0.8351, "fixed": 5.106, "drop_mps": 2.855, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.46}
{"example_id": "fcea5484-023d-4ff1-8230-f2b76492cea2:11202:239898863:111", "bend_key": "pittsburgh:239898863", "model": 0.835, "fixed": 5.106, "drop_mps": 1.112, "min_radius_m": 9.2206, "deflection_deg": 137.177, "in_intersection": true, "stopped": false, "lead_frac": 0.94, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.23}
{"example_id": "259603a3-710e-4932-b311-eb70af0a48f7:32576:400454388:111", "bend_key": "pittsburgh:400454388", "model": 0.8345, "fixed": 5.104, "drop_mps": 0.032, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.793, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.95}
{"example_id": "8a11a918-ffa1-460a-9cef-b05515ce1501:32576:400454388:111", "bend_key": "pittsburgh:400454388", "model": 0.8345, "fixed": 5.104, "drop_mps": 0.032, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.793, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.95}
{"example_id": "b236db86-b508-4136-9c69-cfc7b4dee632:40160:403539678:111", "bend_key": "pittsburgh:403539678", "model": 0.8329, "fixed": 5.104, "drop_mps": 0.501, "min_radius_m": 9.2368, "deflection_deg": 137.2064, "in_intersection": true, "stopped": false, "lead_frac": 0.321, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.5}
{"example_id": "e99f0734-8270-4ed1-85ac-3b554ed9e847:AV:228816367:188", "bend_key": "pittsburgh:228816367", "model": 0.8264, "fixed": 5.156, "drop_mps": 0.715, "min_radius_m": 9.2206, "deflection_deg": 137.5453, "in_intersection": true, "stopped": false, "lead_frac": 0.25, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 10.92}
{"example_id": "f718c139-4fc5-40f4-af6c-e3f9b12698bd:132810:239898863:188", "bend_key": "pittsburgh:239898863", "model": 0.8263, "fixed": 5.156, "drop_mps": 0.038, "min_radius_m": 9.2206, "deflection_deg": 137.5468, "in_intersection": true, "stopped": false, "lead_frac": 0.092, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 3.97}
{"example_id": "6762d873-30bf-453c-ba2b-8cf440731644:79551:197050502:164", "bend_key": "pittsburgh:197050502", "model": 0.8078, "fixed": 4.159, "drop_mps": 2.486, "min_radius_m": 11.3943, "deflection_deg": 94.8246, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 6.42}
{"example_id": "eba53911-236d-4944-baeb-6bbc41a7f628:42714:358036265:60", "bend_key": "pittsburgh:358036265", "model": 0.8051, "fixed": 4.572, "drop_mps": 1.976, "min_radius_m": 18.2429, "deflection_deg": 85.3357, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.22}
{"example_id": "a35083ee-eb57-4c73-b21e-d03bf87769e1:8066:358021581:42", "bend_key": "pittsburgh:358021581", "model": 0.7785, "fixed": 4.543, "drop_mps": 1.879, "min_radius_m": 13.0401, "deflection_deg": 86.3946, "in_intersection": true, "stopped": false, "lead_frac": 0.255, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.55}
{"example_id": "3d5e42cc-398f-444d-9e8b-48af8a104b6a:22415:199309140:118", "bend_key": "pittsburgh:199309140", "model": 0.7655, "fixed": 4.77, "drop_mps": 1.994, "min_radius_m": 15.6734, "deflection_deg": 89.3627, "in_intersection": true, "stopped": false, "lead_frac": 0.935, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.19}
{"example_id": "69f5f3bb-09d4-4e5e-bca6-5049013c8727:81873:191415243:118", "bend_key": "pittsburgh:191415243", "model": 0.7655, "fixed": 4.77, "drop_mps": 1.577, "min_radius_m": 15.6734, "deflection_deg": 89.3627, "in_intersection": true, "stopped": true, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 0.0}
{"example_id": "f39b7777-f5f9-4733-bf91-44e0313a9dc1:64855:239916057:106", "bend_key": "pittsburgh:239916057", "model": 0.7638, "fixed": 4.764, "drop_mps": 0.556, "min_radius_m": 15.7743, "deflection_deg": 89.3558, "in_intersection": true, "stopped": false, "lead_frac": 0.318, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 3.07}
{"example_id": "94a09be4-0b54-40a5-8a92-275bd9aa5881:154834:358010942:72", "bend_key": "pittsburgh:358010942", "model": 0.7628, "fixed": 4.574, "drop_mps": 0.526, "min_radius_m": 13.3726, "deflection_deg": 87.7273, "in_intersection": true, "stopped": false, "lead_frac": 0.829, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 10.09}
```

## Slowdowns the fixed rule caught and the model did not

```json
{"example_id": "e562bdee-772f-4322-a128-0382cc95ea29:AV:236014334:216", "bend_key": "pittsburgh:236014334", "model": 0.1054, "fixed": 4.408, "drop_mps": 5.761, "min_radius_m": 40.977, "deflection_deg": 54.1419, "in_intersection": false, "stopped": false, "lead_frac": 0.424, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 10.78}
{"example_id": "c454954d-d2f1-4d3e-b92c-8cdc58fdfbc8:AV:293177958:120", "bend_key": "pittsburgh:293177958", "model": 0.1176, "fixed": 4.943, "drop_mps": 5.771, "min_radius_m": 42.288, "deflection_deg": 71.1338, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.35}
{"example_id": "51040275-b1cb-4270-a392-db6bae174217:AV:279743616:149", "bend_key": "pittsburgh:279743616", "model": 0.1482, "fixed": 5.467, "drop_mps": 3.735, "min_radius_m": 10.5592, "deflection_deg": 109.7055, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 2.1}
{"example_id": "47ff6a0f-27a3-4f6e-b66f-b8659fdac5e2:34192:301210479:190", "bend_key": "pittsburgh:301210479", "model": 0.1493, "fixed": 5.465, "drop_mps": 5.374, "min_radius_m": 10.5792, "deflection_deg": 109.7429, "in_intersection": true, "stopped": false, "lead_frac": 0.898, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 12.25}
{"example_id": "5ec2b2c5-c2e0-422a-96ae-0ebafb3510bd:6077:276659223:190", "bend_key": "pittsburgh:276659223", "model": 0.1493, "fixed": 5.465, "drop_mps": 4.746, "min_radius_m": 10.5792, "deflection_deg": 109.7429, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 12.12}
{"example_id": "ddc3ad39-18f0-48b9-b04c-c8b6bc6bef07:2067:478324452:190", "bend_key": "pittsburgh:478324452", "model": 0.15, "fixed": 5.467, "drop_mps": 6.809, "min_radius_m": 10.5557, "deflection_deg": 109.7644, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 16.65}
{"example_id": "7a247bba-5d93-4070-ae92-060d399da09b:AV:400411604:150", "bend_key": "pittsburgh:400411604", "model": 0.1534, "fixed": 5.344, "drop_mps": 9.8, "min_radius_m": 10.551, "deflection_deg": 119.8938, "in_intersection": true, "stopped": false, "lead_frac": 0.562, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 10.91}
{"example_id": "98caf0fb-fec4-40b0-94a3-c200cdec4259:2320:410988295:191", "bend_key": "pittsburgh:410988295", "model": 0.1557, "fixed": 5.341, "drop_mps": 3.607, "min_radius_m": 10.5784, "deflection_deg": 119.6743, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 11.64}
{"example_id": "98caf0fb-fec4-40b0-94a3-c200cdec4259:2441:410988295:191", "bend_key": "pittsburgh:410988295", "model": 0.1557, "fixed": 5.341, "drop_mps": 5.443, "min_radius_m": 10.5784, "deflection_deg": 119.6743, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 12.33}
{"example_id": "4f0b2afe-f4f1-4694-a5d5-479800edbe7f:44782:232274889:191", "bend_key": "pittsburgh:232274889", "model": 0.1558, "fixed": 5.338, "drop_mps": 8.943, "min_radius_m": 10.6164, "deflection_deg": 119.4894, "in_intersection": true, "stopped": false, "lead_frac": 0.5, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 12.73}
{"example_id": "c36534c3-001c-4c3f-a075-9ce7256c4c93:27885:410988295:312", "bend_key": "pittsburgh:410988295", "model": 0.1559, "fixed": 5.468, "drop_mps": 7.378, "min_radius_m": 10.551, "deflection_deg": 109.7724, "in_intersection": true, "stopped": false, "lead_frac": 0.196, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 16.79}
{"example_id": "c8ecd6f9-d73c-4d58-a61b-15f100784e89:50915:358012019:312", "bend_key": "pittsburgh:358012019", "model": 0.1559, "fixed": 5.468, "drop_mps": 7.05, "min_radius_m": 10.551, "deflection_deg": 109.7724, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 18.05}
{"example_id": "f8fee92f-bf61-40aa-896d-7eb47a95dc4c:1551:470263349:191", "bend_key": "pittsburgh:470263349", "model": 0.1561, "fixed": 5.34, "drop_mps": 4.608, "min_radius_m": 10.596, "deflection_deg": 119.414, "in_intersection": true, "stopped": false, "lead_frac": 0.747, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 10.67}
{"example_id": "a28fb7e4-80b0-43cd-bfdc-b73b07072f7f:5043:239872566:69", "bend_key": "pittsburgh:239872566", "model": 0.157, "fixed": 5.467, "drop_mps": 8.129, "min_radius_m": 10.5554, "deflection_deg": 109.7243, "in_intersection": true, "stopped": false, "lead_frac": 0.744, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 11.94}
{"example_id": "5a0b6aa2-8b05-493e-b915-99edb9192203:2412:478324452:69", "bend_key": "pittsburgh:478324452", "model": 0.1577, "fixed": 5.466, "drop_mps": 8.802, "min_radius_m": 10.5741, "deflection_deg": 109.7159, "in_intersection": true, "stopped": false, "lead_frac": 0.4, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 12.71}
```

# Failure analysis: washington-dc

Slowdown passes: 1605. Model top-10% bends with no observed slowdown: 179 of 313.

| Slowdown passes | Count |
|---|---:|
| caught by model only | 142 |
| caught by fixed rule only | 147 |
| missed by both | 1269 |

## Slices (meta fields the model never sees)

Miss lift = share of model misses in the slice / share of all slowdowns in the slice. Above 1 means the model misses this slice more than its size predicts.

| Slice | Passes | Slowdown rate | AUROC model | AUROC fixed | AUROC ablation | Where MAE model (m) | Where MAE fixed (m) | Miss lift |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| apex in intersection | 5112 | 0.277 | 0.542 | 0.522 | 0.552 | 9.8 | 9.9 | 0.99 |
| not in intersection | 938 | 0.201 | 0.569 | 0.477 | 0.571 | 10.3 | 10.5 | 1.04 |
| came to a stop (<0.5 m/s) | 278 | 0.209 | 0.636 | 0.612 | 0.619 | 10.1 | 10.1 | 1.04 |
| lead vehicle >50% of approach | 2378 | 0.254 | 0.554 | 0.554 | 0.553 | 10.4 | 10.7 | 1.05 |
| no lead vehicle | 2254 | 0.247 | 0.585 | 0.535 | 0.601 | 9.6 | 9.7 | 0.98 |
| reversal (S-bend) after | 297 | 0.242 | 0.513 | 0.529 | 0.498 | 10.4 | 10.5 | 1.07 |
| junction guessed in path | 2272 | 0.335 | 0.582 | 0.549 | 0.565 | 9.7 | 9.9 | 1.00 |
| road known <40 m after entry | 589 | 0.171 | 0.555 | 0.511 | 0.517 | 10.1 | 10.2 | 1.02 |
| road known <80 m before entry | 499 | 0.248 | 0.530 | 0.485 | 0.581 | 9.5 | 9.5 | 0.99 |
| min radius <20 m | 4281 | 0.289 | 0.512 | 0.485 | 0.523 | 9.5 | 9.7 | 0.98 |
| min radius 20-50 m | 1145 | 0.259 | 0.585 | 0.555 | 0.585 | 11.0 | 10.9 | 1.05 |
| min radius 50-100 m | 624 | 0.115 | 0.401 | 0.362 | 0.545 | 11.0 | 11.2 | 1.10 |
| turn <45 deg | 1091 | 0.174 | 0.463 | 0.425 | 0.510 | 10.7 | 10.9 | 1.09 |
| turn 45-90 deg | 3132 | 0.316 | 0.542 | 0.502 | 0.536 | 9.8 | 10.0 | 1.04 |
| turn >=90 deg | 1827 | 0.233 | 0.560 | 0.558 | 0.599 | 9.4 | 9.5 | 0.87 |
| approach speed <5 m/s | 979 | 0.177 | 0.611 | 0.605 | 0.576 | 12.5 | 12.8 | 1.02 |
| approach speed 5-10 m/s | 2516 | 0.266 | 0.561 | 0.519 | 0.572 | 10.1 | 10.4 | 1.02 |
| approach speed >=10 m/s | 2555 | 0.298 | 0.531 | 0.510 | 0.558 | 8.9 | 9.0 | 0.98 |

## Slowdowns the model ranked lowest

```json
{"example_id": "99fe8075-054c-4275-abd5-232b104b9074:AV:197152433:156", "bend_key": "washington-dc:197152433", "model": 0.0562, "fixed": 2.398, "drop_mps": 4.69, "min_radius_m": 87.3718, "deflection_deg": 15.2852, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.88}
{"example_id": "8f011842-f980-4cd8-a82d-6f1c286731cf:12575:216120273:119", "bend_key": "washington-dc:216120273", "model": 0.0581, "fixed": 3.42, "drop_mps": 4.401, "min_radius_m": 88.4861, "deflection_deg": 26.7522, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.14}
{"example_id": "2d661284-1f06-4b39-b5dd-053f679add8d:AV:216130261:125", "bend_key": "washington-dc:216130261", "model": 0.0705, "fixed": 3.492, "drop_mps": 5.326, "min_radius_m": 82.2878, "deflection_deg": 25.2395, "in_intersection": false, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 7.72}
{"example_id": "056d2bd7-b884-48ad-9aa7-5438c8ef300f:AV:364760815:146", "bend_key": "washington-dc:364760815", "model": 0.0916, "fixed": 1.732, "drop_mps": 9.321, "min_radius_m": 63.8836, "deflection_deg": 15.2161, "in_intersection": false, "stopped": false, "lead_frac": 0.036, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.32}
{"example_id": "0590fd46-b118-43cf-a84b-d96f83348616:24243:364807535:118", "bend_key": "washington-dc:364807535", "model": 0.0935, "fixed": 2.673, "drop_mps": 4.585, "min_radius_m": 62.1387, "deflection_deg": 15.2541, "in_intersection": true, "stopped": false, "lead_frac": 0.493, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.34}
{"example_id": "792c50bc-fb56-49d8-b6bc-3ba82889304d:24243:364807535:118", "bend_key": "washington-dc:364807535", "model": 0.0935, "fixed": 2.673, "drop_mps": 4.585, "min_radius_m": 62.1387, "deflection_deg": 15.2541, "in_intersection": true, "stopped": false, "lead_frac": 0.493, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 11.34}
{"example_id": "b24778d6-fc81-4c77-b508-fb42695112ca:125022:414993702:114", "bend_key": "washington-dc:414993702", "model": 0.0936, "fixed": 2.399, "drop_mps": 3.687, "min_radius_m": 56.7521, "deflection_deg": 18.3015, "in_intersection": false, "stopped": false, "lead_frac": 0.859, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 9.97}
{"example_id": "5b6c826d-1c68-45f5-a47b-e2edf28c3b74:57362:400570902:111", "bend_key": "washington-dc:400570902", "model": 0.0952, "fixed": 2.64, "drop_mps": 3.505, "min_radius_m": 55.9452, "deflection_deg": 18.8127, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 9.08}
{"example_id": "5b6c826d-1c68-45f5-a47b-e2edf28c3b74:57369:400570902:111", "bend_key": "washington-dc:400570902", "model": 0.0952, "fixed": 2.64, "drop_mps": 3.226, "min_radius_m": 55.9452, "deflection_deg": 18.8127, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.23}
{"example_id": "a4bfc243-968a-420e-a308-13a4f2942226:57362:400570902:111", "bend_key": "washington-dc:400570902", "model": 0.0952, "fixed": 2.64, "drop_mps": 3.505, "min_radius_m": 55.9452, "deflection_deg": 18.8127, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 9.08}
{"example_id": "a4bfc243-968a-420e-a308-13a4f2942226:57369:400570902:111", "bend_key": "washington-dc:400570902", "model": 0.0952, "fixed": 2.64, "drop_mps": 3.226, "min_radius_m": 55.9452, "deflection_deg": 18.8127, "in_intersection": false, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.23}
{"example_id": "42665a3a-ebf0-4184-9ac0-d886f5b3ab29:AV:398762807:129", "bend_key": "washington-dc:398762807", "model": 0.0989, "fixed": 2.594, "drop_mps": 6.821, "min_radius_m": 46.6899, "deflection_deg": 21.8835, "in_intersection": true, "stopped": false, "lead_frac": 0.038, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 2.72}
{"example_id": "65de6110-6b6d-4324-b2a0-628d7140ad6b:174477:216121069:118", "bend_key": "washington-dc:216121069", "model": 0.099, "fixed": 3.193, "drop_mps": 3.84, "min_radius_m": 75.9052, "deflection_deg": 22.0094, "in_intersection": false, "stopped": false, "lead_frac": 0.039, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.37}
{"example_id": "c3277d36-261a-41c8-a0c5-daee8c94ad08:57778:216121069:118", "bend_key": "washington-dc:216121069", "model": 0.099, "fixed": 3.193, "drop_mps": 4.402, "min_radius_m": 75.9052, "deflection_deg": 22.0094, "in_intersection": false, "stopped": false, "lead_frac": 0.018, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 12.69}
{"example_id": "c83605ae-6f86-4209-b7db-aeae00f69e88:112322:197152549:60", "bend_key": "washington-dc:197152549", "model": 0.1011, "fixed": 3.118, "drop_mps": 3.565, "min_radius_m": 74.3718, "deflection_deg": 21.8272, "in_intersection": false, "stopped": false, "lead_frac": 0.358, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.44}
```

## Non-slowdowns the model ranked highest

```json
{"example_id": "a9688ce4-691b-4416-92fe-95de01eaa3b0:240822:415077944:106", "bend_key": "washington-dc:415077944", "model": 0.8699, "fixed": 4.673, "drop_mps": 1.997, "min_radius_m": 15.7081, "deflection_deg": 88.7793, "in_intersection": true, "stopped": false, "lead_frac": 0.231, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.72}
{"example_id": "6841418c-688c-4903-a683-e4f1b8c21d63:AV:415023111:142", "bend_key": "washington-dc:415023111", "model": 0.8379, "fixed": 4.594, "drop_mps": 2.672, "min_radius_m": 13.1019, "deflection_deg": 92.4197, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.95}
{"example_id": "25c45454-b188-4c2e-bbaf-7c2cd1700176:154682:295387037:84", "bend_key": "washington-dc:295387037", "model": 0.8233, "fixed": 4.55, "drop_mps": 0.375, "min_radius_m": 17.7602, "deflection_deg": 78.3608, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.04}
{"example_id": "22bfa8f3-45dd-45a1-83c1-01b00c44b62c:38091:216077833:76", "bend_key": "washington-dc:216077833", "model": 0.82, "fixed": 4.503, "drop_mps": 1.734, "min_radius_m": 17.7227, "deflection_deg": 77.9763, "in_intersection": true, "stopped": false, "lead_frac": 0.859, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.87}
{"example_id": "1b26d63f-9dc1-4ef8-9ac5-7bf4e508d7a0:77999:216077833:123", "bend_key": "washington-dc:216077833", "model": 0.7975, "fixed": 4.497, "drop_mps": 1.476, "min_radius_m": 17.82, "deflection_deg": 77.9837, "in_intersection": true, "stopped": false, "lead_frac": 0.02, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.52}
{"example_id": "8a5fe46c-34ce-43b1-9182-3561d948c62c:21161:239016418:123", "bend_key": "washington-dc:239016418", "model": 0.7975, "fixed": 4.497, "drop_mps": 2.886, "min_radius_m": 17.82, "deflection_deg": 77.9837, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 8.43}
{"example_id": "97e5a92b-f5ed-4ffb-bf80-6db434e5db24:75490:290227237:123", "bend_key": "washington-dc:290227237", "model": 0.792, "fixed": 4.5, "drop_mps": 2.599, "min_radius_m": 17.7666, "deflection_deg": 77.9872, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 2, "v_start_mps": 10.29}
{"example_id": "e08f9da8-f392-47a9-8e0a-254612d4402f:29923:193413688:134", "bend_key": "washington-dc:193413688", "model": 0.7906, "fixed": 4.542, "drop_mps": 1.148, "min_radius_m": 17.8986, "deflection_deg": 75.8197, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.55}
{"example_id": "a861c8af-9215-4125-879d-9929131a0483:9553:275101091:120", "bend_key": "washington-dc:275101091", "model": 0.7807, "fixed": 4.06, "drop_mps": 1.308, "min_radius_m": 13.5203, "deflection_deg": 77.19, "in_intersection": true, "stopped": false, "lead_frac": 0.517, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 9.4}
{"example_id": "4e44742d-810a-41e7-9e11-52986edcca05:19372:239009920:102", "bend_key": "washington-dc:239009920", "model": 0.774, "fixed": 4.642, "drop_mps": 1.408, "min_radius_m": 17.008, "deflection_deg": 89.5095, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 12.02}
{"example_id": "2c3c7f2b-5c52-4d13-9062-44cd2127a338:16982:295387856:133", "bend_key": "washington-dc:295387856", "model": 0.7574, "fixed": 4.589, "drop_mps": 2.601, "min_radius_m": 17.931, "deflection_deg": 76.3456, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 11.49}
{"example_id": "a17c65dc-2b9a-4870-b108-bf4d320148d7:12598:414991030:181", "bend_key": "washington-dc:414991030", "model": 0.7417, "fixed": 4.669, "drop_mps": 2.819, "min_radius_m": 14.2686, "deflection_deg": 88.072, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 9.64}
{"example_id": "140e6c73-5755-45c5-a219-471e40311263:3093:364727312:241", "bend_key": "washington-dc:364727312", "model": 0.7359, "fixed": 4.473, "drop_mps": 0.217, "min_radius_m": 15.6311, "deflection_deg": 96.3836, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 14.57}
{"example_id": "dfefdea9-c961-4e86-becd-59495de14cbe:AV:239041609:146", "bend_key": "washington-dc:239041609", "model": 0.7235, "fixed": 4.31, "drop_mps": 2.019, "min_radius_m": 12.0958, "deflection_deg": 89.2615, "in_intersection": true, "stopped": false, "lead_frac": 0.118, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 8.44}
{"example_id": "30b4060e-59c7-4e47-b980-a91e209d3e84:1633:364727312:85", "bend_key": "washington-dc:364727312", "model": 0.7235, "fixed": 5.632, "drop_mps": 0.144, "min_radius_m": 15.595, "deflection_deg": 106.2165, "in_intersection": true, "stopped": false, "lead_frac": 0.056, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.88}
```

## Slowdowns the fixed rule caught and the model did not

```json
{"example_id": "0150e38a-e64f-48f6-941b-637776a53124:170484:239022887:103", "bend_key": "washington-dc:239022887", "model": 0.1222, "fixed": 5.991, "drop_mps": 4.277, "min_radius_m": 17.2359, "deflection_deg": 112.2707, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.52}
{"example_id": "72ac2714-252d-4ae5-b594-062b6aa440a5:28105:216078079:93", "bend_key": "washington-dc:216078079", "model": 0.1297, "fixed": 4.991, "drop_mps": 3.361, "min_radius_m": 36.2412, "deflection_deg": 72.7662, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.66}
{"example_id": "3682428f-709b-4040-b7a5-3dbde54ae82a:70096:239023093:119", "bend_key": "washington-dc:239023093", "model": 0.1334, "fixed": 4.987, "drop_mps": 4.517, "min_radius_m": 17.7506, "deflection_deg": 88.4379, "in_intersection": true, "stopped": false, "lead_frac": 0.024, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 10.54}
{"example_id": "d9b835d3-a2a6-47e6-a773-394a963cb3bf:77706:239022956:103", "bend_key": "washington-dc:239022956", "model": 0.1386, "fixed": 4.925, "drop_mps": 4.164, "min_radius_m": 18.1612, "deflection_deg": 87.6654, "in_intersection": true, "stopped": false, "lead_frac": 0.825, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 5.6}
{"example_id": "f1175967-0a84-46ae-9f59-f5bc815ca80f:32493:364737896:151", "bend_key": "washington-dc:364737896", "model": 0.1388, "fixed": 4.929, "drop_mps": 4.694, "min_radius_m": 18.0916, "deflection_deg": 87.7059, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.0}
{"example_id": "0767b532-aa77-4383-a154-203e0b37eeb6:17665:414996223:122", "bend_key": "washington-dc:414996223", "model": 0.1401, "fixed": 4.934, "drop_mps": 5.573, "min_radius_m": 17.9885, "deflection_deg": 87.6826, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 7.7}
{"example_id": "7e5158fb-c440-470c-a564-7bd0aab5564f:85294:190433989:107", "bend_key": "washington-dc:190433989", "model": 0.1403, "fixed": 4.952, "drop_mps": 4.387, "min_radius_m": 17.6663, "deflection_deg": 88.0777, "in_intersection": true, "stopped": false, "lead_frac": 0.183, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 8.79}
{"example_id": "ac21449a-58c0-4d70-bef9-5a429daf6827:14454:239023093:107", "bend_key": "washington-dc:239023093", "model": 0.1403, "fixed": 4.948, "drop_mps": 7.241, "min_radius_m": 17.7506, "deflection_deg": 88.0675, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.99}
{"example_id": "3e6abe0a-a9eb-4dc2-81f4-1447eecf0494:58533:197116423:120", "bend_key": "washington-dc:197116423", "model": 0.1409, "fixed": 4.952, "drop_mps": 6.673, "min_radius_m": 17.6663, "deflection_deg": 88.0609, "in_intersection": true, "stopped": false, "lead_frac": 0.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 4.64}
{"example_id": "24292cc6-f6a5-4b0d-86e9-6d15b905c452:269511:438757382:105", "bend_key": "washington-dc:438757382", "model": 0.1424, "fixed": 4.97, "drop_mps": 7.749, "min_radius_m": 18.0564, "deflection_deg": 88.5056, "in_intersection": true, "stopped": true, "lead_frac": 0.7, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.8}
{"example_id": "6da47331-085e-4c5d-9314-5dcba3e82819:AV:443535957:105", "bend_key": "washington-dc:443535957", "model": 0.1424, "fixed": 4.97, "drop_mps": 6.658, "min_radius_m": 18.0564, "deflection_deg": 88.5056, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 6.42}
{"example_id": "0150e38a-e64f-48f6-941b-637776a53124:171158:239023118:101", "bend_key": "washington-dc:239023118", "model": 0.1836, "fixed": 5.926, "drop_mps": 3.701, "min_radius_m": 15.8309, "deflection_deg": 113.1407, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 3.33}
{"example_id": "7ef9d43a-224a-4cbe-a3ce-7869e7970dcf:159243:187815433:97", "bend_key": "washington-dc:187815433", "model": 0.2022, "fixed": 5.05, "drop_mps": 3.849, "min_radius_m": 12.4039, "deflection_deg": 88.5489, "in_intersection": true, "stopped": false, "lead_frac": 1.0, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 6.79}
{"example_id": "f1175967-0a84-46ae-9f59-f5bc815ca80f:32671:364738030:148", "bend_key": "washington-dc:364738030", "model": 0.2037, "fixed": 5.686, "drop_mps": 5.508, "min_radius_m": 15.691, "deflection_deg": 101.0423, "in_intersection": true, "stopped": false, "lead_frac": 0.638, "reversal_after": false, "forks_guessed": 1, "v_start_mps": 4.1}
{"example_id": "3e6abe0a-a9eb-4dc2-81f4-1447eecf0494:57651:197116512:125", "bend_key": "washington-dc:197116512", "model": 0.2044, "fixed": 5.681, "drop_mps": 4.859, "min_radius_m": 15.7654, "deflection_deg": 100.9428, "in_intersection": true, "stopped": false, "lead_frac": 0.943, "reversal_after": false, "forks_guessed": 0, "v_start_mps": 3.96}
```
