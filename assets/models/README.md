## Character and delivery models

See the [resource licence notices](../RESOURCE_LICENSES.txt) for attribution and terms.

| Runtime file | Scene use |
| --- | --- |
| `Man.glb` | Courier, pedestrians and riders. Idle, walk, run, seated and clapping clips. Target height 1.76 m. |
| `Animated Woman.glb` | Pedestrians. Idle and walking clips. Target height 1.67 m. |
| `Delivery Box.glb` | Courier parcel and tuk-tuk cargo. Target height 0.25 m. |

Android uses Thermion instances for these actors. The Flutter painter uses
the same GLB meshes, skin and clips during startup and on web. The flashlight
beam and alley dog encounter use the existing gameplay effects.

## Driving scene models

A Flutter Ticker advances driving, traffic, and the camera. On Android,
Thermion renders the meshes below over the Flutter landscape painter. The HUD
stays above both layers. The Flutter painter draws the full scene on web and
during native renderer startup or fallback. The native scene uses the
`dusk_ibl.ktx` cubemap with five mip levels and diffuse lighting coefficients,
plus a directional dusk light.

| Asset | Placement and normalization |
| --- | --- |
| `tuktuk.glb` | Player, traffic and parked instances share the same asset. Uniform scale to 2.67 m long (about 0.90×), with a 180° base yaw to align its authored +Z front with the game camera coordinates. The lowest point sits at the lane elevation. Tires and rims share mesh nodes across all three wheels. Individually named wheels in future exports can steer and roll with their vehicle. |
| `Bicycle.glb` | Player and traffic instances. Uniform length 1.80 m (about 0.50×) along the authored +X front axis, with a 90° base yaw. |
| `Motorcycle.glb` | Player and traffic instances and roadside parking. Uniform length 2.06 m (about 0.016×) along the authored −Z front axis, with a 0° base yaw. |
| `mosque.glb` | Indicative exterior for مسجد الحمادة القديم, resized to 21 × 10.6 × 15.8 m and rotated 180° to align the model with the street. The display name is `ownerConfirmed` and visual status is `unverifiedNeedsLocalReference`. The exterior signage and interaction plaque use the existing Arabic name and anchors. |
| `Car.glb`, `Bus.glb` | Traffic meshes used in both worlds. Target lengths 3.82 and 4.34 m. |
| `Brown Building.glb`, `Building Red.glb`, `Building Green.glb` | Buildings scaled to the existing story lots and mapped city blocks. |
| `Tree.glb`, `Street Light.glb` | Roadside trees and lamps. The story uses the same lamp model at the railway and canal bridge. |
| `Power Box.glb`, `Shovel.glb` | Props at the power switch and El Hamada tools interaction points. |
| `Bench.glb`, `Fire hydrant.glb`, `Planter & Bushes.glb` | Sidewalk props. Story target heights 1.03, 0.77 and 0.68 m. |
| `Barrel.glb`, `Cardboard Boxes.glb` | Sidewalk props. Story target heights 0.92 and 0.53 m. |

The vehicles use the existing `DriveVehicle` stats and are grounded at the lane
elevation. Roadside props are grounded on the sidewalk and rotated per
placement in `lib/game/drive_world_models.dart`. The story, city, and vehicle
showroom use the same vehicle files. The route geometry, rail crossing
equipment, Arabic signs, and interactive workshop use their original geometry.

## Road surface

The story and mapped city share the asphalt palette from the authored
`road_straight` material in `Road Bits.glb`. The road shader
repeats at five metres along the existing map geometry. The railway crossing
keeps its concrete slabs and the mapped bridges retain their ramps and widths.

## El Tal El Kebir city models

The city uses root-level copies of Brown Building, Building Red, Building Green,
Bus Stop, Bench, Bicycle, Motorcycle, Fire hydrant, Planter & Bushes, Barrel,
and Cardboard Boxes. The root also supplies the existing mosque and tuk-tuk.
The city scales its building and prop instances to the footprints calculated
by the city builder.

## Source GLB inventory

The inventory lists the 97 library files and two standalone models. Runtime copies appear in the tables above.

### Root (2)

| File | Meshes | Nodes | Textures |
| --- | ---: | ---: | ---: |
| `mosque.glb` | 1 | 1 | 0 |
| `tuktuk.glb` | 21 | 42 | 1 |

### City model library (57)

| File | Meshes | Nodes | Textures |
| --- | ---: | ---: | ---: |
| `Adventurer.glb` | 5 | 86 | 0 |
| `Air conditioner.glb` | 1 | 1 | 1 |
| `Animated Woman-nIItLV9nxS.glb` | 4 | 85 | 0 |
| `Animated Woman-qJ2gsTUBHL.glb` | 4 | 85 | 0 |
| `Animated Woman.glb` | 1 | 51 | 1 |
| `ATM.glb` | 1 | 2 | 0 |
| `Bench.glb` | 1 | 1 | 0 |
| `Bicycle.glb` | 1 | 1 | 1 |
| `Big Building.glb` | 1 | 2 | 0 |
| `Billboard.glb` | 2 | 2 | 1 |
| `Box.glb` | 1 | 2 | 1 |
| `Brown Building.glb` | 1 | 2 | 0 |
| `Building Green.glb` | 1 | 2 | 0 |
| `Building Red Corner.glb` | 1 | 2 | 0 |
| `Building Red.glb` | 1 | 2 | 0 |
| `Bus stop sign.glb` | 1 | 2 | 0 |
| `Bus Stop.glb` | 1 | 1 | 0 |
| `Bus.glb` | 1 | 1 | 1 |
| `Car-unqqkULtRU.glb` | 4 | 4 | 0 |
| `Car.glb` | 4 | 4 | 0 |
| `Cone.glb` | 1 | 1 | 0 |
| `Debris Papers.glb` | 1 | 2 | 0 |
| `Dumpster.glb` | 1 | 2 | 0 |
| `Fence End.glb` | 1 | 2 | 0 |
| `Fence Piece.glb` | 1 | 2 | 0 |
| `Fence.glb` | 1 | 1 | 0 |
| `Fire Exit.glb` | 1 | 2 | 0 |
| `Fire hydrant.glb` | 1 | 1 | 0 |
| `Floor Hole.glb` | 1 | 2 | 0 |
| `Flower Pot-Kgt363WkKd.glb` | 1 | 2 | 0 |
| `Flower Pot.glb` | 1 | 2 | 0 |
| `Gb Blank.glb` | 1 | 2 | 0 |
| `Greenhouse.glb` | 1 | 1 | 0 |
| `Mailbox.glb` | 1 | 2 | 0 |
| `Man.glb` | 1 | 45 | 0 |
| `Manhole Cover.glb` | 1 | 2 | 0 |
| `Motorcycle.glb` | 1 | 1 | 1 |
| `Pickup Truck.glb` | 4 | 5 | 1 |
| `Pizza Corner.glb` | 1 | 2 | 0 |
| `Planter & Bushes.glb` | 1 | 2 | 0 |
| `Police Car.glb` | 4 | 4 | 0 |
| `Power Box.glb` | 1 | 2 | 0 |
| `RB Blank.glb` | 1 | 2 | 0 |
| `Road Bits.glb` | 6 | 7 | 1 |
| `Rock band poster.glb` | 1 | 1 | 0 |
| `Roof Exit.glb` | 1 | 2 | 0 |
| `Sports Car-Gzj704DXdr.glb` | 4 | 5 | 1 |
| `Sports Car.glb` | 4 | 4 | 0 |
| `Stop sign.glb` | 1 | 1 | 1 |
| `SUV.glb` | 4 | 4 | 0 |
| `Traffic Light.glb` | 1 | 2 | 1 |
| `trah bag grey.glb` | 1 | 1 | 0 |
| `Trash Can.glb` | 1 | 1 | 0 |
| `Tree.glb` | 1 | 1 | 1 |
| `Van.glb` | 1 | 1 | 1 |
| `Washing Line.glb` | 1 | 2 | 0 |
| `Yellow Post-it.glb` | 1 | 1 | 0 |

### Street prop library (40)

| File | Meshes | Nodes | Textures |
| --- | ---: | ---: | ---: |
| `Axe.glb` | 1 | 2 | 0 |
| `Barrel.glb` | 1 | 2 | 1 |
| `Barrier Single.glb` | 1 | 2 | 0 |
| `Bottle-SU28ptta34.glb` | 1 | 2 | 1 |
| `Bottle.glb` | 1 | 2 | 0 |
| `Box.glb` | 1 | 2 | 1 |
| `Brick Wall-7uEf9KAU9q.glb` | 1 | 2 | 0 |
| `Brick Wall.glb` | 1 | 2 | 0 |
| `Bricks.glb` | 1 | 2 | 0 |
| `Bus stop sign.glb` | 1 | 2 | 0 |
| `Bus Stop.glb` | 1 | 1 | 0 |
| `Cardboard Boxes-V9KbWC8Vd6.glb` | 1 | 2 | 0 |
| `Cardboard Boxes.glb` | 1 | 2 | 0 |
| `Crushed Soda Can.glb` | 1 | 1 | 0 |
| `Debris Papers-MujITy1NRR.glb` | 1 | 2 | 0 |
| `Debris Papers.glb` | 1 | 2 | 0 |
| `Debris Pile.glb` | 1 | 2 | 0 |
| `Dumpster.glb` | 1 | 2 | 0 |
| `Fence Long.glb` | 1 | 2 | 0 |
| `Gas Can.glb` | 1 | 2 | 0 |
| `Mailbox.glb` | 1 | 2 | 0 |
| `Metal Fence.glb` | 1 | 2 | 1 |
| `Phone.glb` | 1 | 2 | 0 |
| `Pipes.glb` | 1 | 2 | 0 |
| `Propane Tank.glb` | 1 | 2 | 0 |
| `Radio.glb` | 1 | 2 | 0 |
| `Shovel.glb` | 1 | 2 | 0 |
| `Sign.glb` | 1 | 2 | 0 |
| `Soda Can.glb` | 1 | 1 | 0 |
| `Sofa Small.glb` | 1 | 2 | 0 |
| `Sofa.glb` | 1 | 2 | 0 |
| `Stop sign.glb` | 1 | 1 | 1 |
| `Street Light.glb` | 1 | 2 | 0 |
| `Tires.glb` | 1 | 2 | 0 |
| `Torch.glb` | 1 | 2 | 0 |
| `Trash Bag.glb` | 1 | 2 | 1 |
| `Trash Bags.glb` | 1 | 2 | 1 |
| `Trash Container Open.glb` | 1 | 2 | 0 |
| `Wheels Stack.glb` | 1 | 2 | 1 |
| `Wood Planks.glb` | 1 | 2 | 0 |

## Street frontage

Run `python3 tool/build_street_models.py` at the project root to regenerate the four original GLBs. All four have a +Z entrance in glTF space, with a base at Y = 0. The renderer reflects Z and scales each model to its lot.

| Model | Use |
| --- | --- |
| TalOffice.glb | Delivery office with a teal canopy |
| TalMarket.glb | Storefronts with side windows |
| TalTerrace.glb | Three-storey infill |
| TalApartments.glb | Four-storey infill |

Trees use the existing Tree.glb from the city asset collection. Additional houses are scenery with collisions. They do not create delivery jobs or alter saved delivery IDs.
