<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="images/logo_White.png">
    <img src="images/logo_Black.png" alt="MaGE - Map Geometry Engine" width="320">
  </picture>
</p>

<h1 align="center">MaGE - Map Geometry Engine</h1>

<p align="center">
  A BeamNG tool for creating and baking directly in the World Editor
</p>

<p align="center">
  <b>What can you build?</b>
  <br>
  Sidewalks · Traffic islands · Street furniture · Buildings · Bridges · Tunnels · Walls · Objects
</p>

<p align="center">
  <a href="https://www.youtube.com/watch?v=dRWtSTC6UO0">
    <img src="https://img.youtube.com/vi/dRWtSTC6UO0/maxresdefault.jpg" alt="Watch the teaser" width="640">
  </a>
  <br>
  <em>Click the picture to watch the teaser.</em>
</p>

---

**Streets from the generator:**

<table>
  <tr>
    <td align="center" width="450"><img src="images/street_1.jpg" alt="A street from the generator" width="430"></td>
    <td align="center" width="450"><img src="images/street_2.jpg" alt="A street from the generator" width="430"></td>
  </tr>
  <tr>
    <td align="center" width="450"><img src="images/street_3.jpg" alt="A street from the generator" width="430"></td>
    <td align="center" width="450"><img src="images/street_4.jpg" alt="A street from the generator" width="430"></td>
  </tr>
</table>

---

## Installation

**1.** Copy `MaGE_1.0.4.zip` as it is, without extracting it, to:

```
%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods\
```

**2.** In the World Editor (F11): **Window → MaGE → Map Geometry Engine**.

*Up to date with BeamNG 0.41.*

---

<h2 align="center">Toolbox</h2>

<table>
  <tr>
    <th colspan="3">The tools in the editor toolbar</th>
  </tr>
  <tr>
    <td align="center" width="80"><img src="images/icon_create.png" alt="MaGE - Create Tool" width="48"></td>
    <td width="170"><b>Create and spline tool</b></td>
    <td width="650">Create sidewalks, traffic islands, street furniture, walls, bridges, tunnels, buildings, generated buildings, fences, gas stations, stairs and free shapes</td>
  </tr>
  <tr>
    <td align="center"><img src="images/icon_choose.png" alt="MaGE - Choose Tool" width="48"></td>
    <td><b>Choose and edit tool</b></td>
    <td>Click any object the mod made to choose it and edit it</td>
  </tr>
  <tr>
    <td align="center"><img src="images/icon_add.png" alt="MaGE - Add Tool" width="48"></td>
    <td><b>Add tool</b></td>
    <td>One click adds doors, parking entrances and windows to buildings, gates and windows to walls, lowered curbs to sidewalks and openings in railings</td>
  </tr>
</table>

<table>
  <tr>
    <th colspan="3">The buttons at the top of the window</th>
    <th colspan="2">The keys</th>
  </tr>
  <tr>
    <td align="center" width="80"><img src="images/btn_render.png" alt="render" width="40"></td>
    <td width="170"><b>rendered</b></td>
    <td width="290">Turn the object's render on/off</td>
    <td align="center" width="110"><kbd>Delete</kbd></td>
    <td width="250">Deletes the object. For a building: <kbd>Esc</kbd>, then <kbd>Delete</kbd></td>
  </tr>
  <tr>
    <td align="center"><img src="images/btn_source.png" alt="source" width="40"></td>
    <td><b>only the MeshRoad<br>or DecalRoad</b></td>
    <td>Show/hide the object</td>
    <td align="center">Double click<br>or <kbd>Enter</kbd></td>
    <td>Ends the spline</td>
  </tr>
  <tr>
    <td align="center"><img src="images/btn_nodes.png" alt="nodes" width="40"></td>
    <td><b>nodes with the render</b></td>
    <td>Show/hide the object's nodes</td>
    <td align="center"><kbd>Esc</kbd></td>
    <td>Leaves the chosen tool</td>
  </tr>
  <tr>
    <td align="center"><img src="images/btn_update.png" alt="update" width="40"></td>
    <td><b>update objects</b></td>
    <td>Bakes the changes</td>
    <td align="center"><kbd>Ctrl+Z</kbd></td>
    <td>Undoes the last action</td>
  </tr>
  <tr>
    <td align="center"><img src="images/btn_build.png" alt="build" width="40"></td>
    <td><b>rebuild all objects</b></td>
    <td>Bakes everything again</td>
    <td colspan="2"></td>
  </tr>
</table>

---

<a name="nodes"></a>
<h2 align="center">Editing nodes</h2>

<p align="center">
  The same for every spline: sidewalks, traffic islands, walls, bridges, tunnels and fences.
  <br>
  With the create tool, hover over a spline and click it to show its nodes. The settings of the chosen node are at the top of the window:
</p>

<p align="center"><img src="images/nodes.png" width="430"></p>

<table>
  <tr>
    <th colspan="2">Node settings</th>
    <th colspan="2">In the world</th>
  </tr>
  <tr>
    <td align="center" width="110"><img src="images/s_x.png" width="24" align="center"> <img src="images/s_y.png" width="24" align="center"> <img src="images/s_z.png" width="24" align="center"></td>
    <td width="350">Position</td>
    <td align="center" width="160">Drag</td>
    <td width="280">Moves a node</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_width.png" width="24" align="center"> <img src="images/s_height.png" width="24" align="center"></td>
    <td>Width and height</td>
    <td align="center">Click on the line</td>
    <td>A new node</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_link.png" width="24" align="center"></td>
    <td>Joins two ends into one spline. Bridges and tunnels: links them to each other</td>
    <td align="center"><kbd>Ctrl</kbd> + click</td>
    <td>Adds to the selection</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_loop.png" width="24" align="center"></td>
    <td>Closes or opens the spline</td>
    <td align="center"><kbd>Shift</kbd> + click</td>
    <td>Chooses a run of nodes</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_cut.png" width="24" align="center"></td>
    <td>Splits at the chosen node</td>
    <td align="center"><kbd>Alt</kbd></td>
    <td>Arrows for moving precisely</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_arc.png" width="24" align="center"></td>
    <td>Round or sharp corner</td>
    <td align="center"><kbd>Backspace</kbd></td>
    <td>Takes back the last node while drawing</td>
  </tr>
  <tr>
    <td align="center"><img src="images/s_auto.png" width="24" align="center"> <img src="images/s_bank.png" width="24" align="center"></td>
    <td>Bridges and tunnels: fitting to the road and banking, automatic or by hand</td>
    <td align="center"><kbd>Delete</kbd></td>
    <td>Deletes the chosen nodes</td>
  </tr>
</table>

---

<h2 align="center">What do you want to build?</h2>

<table>
  <tr>
    <td align="center" valign="top" width="150"><img src="images/icon_sidewalks.png" width="44"><br><b><a href="#sidewalks">Sidewalks</a></b><br>Sidewalks and traffic islands</td>
    <td align="center" valign="top" width="150"><img src="images/create_streetauto.png" width="44"><br><b><a href="#street-furniture">Street furniture</a></b><br>Signs, lamps, trees and more</td>
    <td align="center" valign="top" width="150"><img src="images/icon_infrastructure.png" width="44"><br><b><a href="#infrastructure">Infrastructure</a></b><br>Walls, bridges and tunnels</td>
    <td align="center" valign="top" width="150"><img src="images/icon_buildings.png" width="44"><br><b><a href="#buildings">Buildings</a></b><br>Any shape, solid or hollow</td>
    <td align="center" valign="top" width="150"><img src="images/create_gen.png" width="44"><br><b><a href="#city">Building generator</a></b><br>A whole street or city at once</td>
    <td align="center" valign="top" width="150"><img src="images/icon_objects.png" width="44"><br><b><a href="#objects">Objects</a> [BETA]</b><br>Fences, gas stations, stairs and shapes</td>
  </tr>
</table>

---

<a name="sidewalks"></a>
<h2 align="center">Sidewalks</h2>

### <img src="images/icon_create.png" width="28" align="center"> Create and edit

<table>
  <tr>
    <td align="center" valign="top" width="225"><img src="images/create_walk.png" width="44"><br><b>Sidewalk</b><br>A click for every node, a double click ends it. Hover and click to edit</td>
    <td align="center" valign="top" width="225"><img src="images/create_island.png" width="44"><br><b>Traffic island</b><br>A click for every node, a click on the first one closes it. Hover and click to edit</td>
    <td align="center" valign="top" width="225"><img src="images/create_isle.png" width="44"><br><b>Island fill</b><br>One click fills the area between the roads</td>
    <td align="center" valign="top" width="225"><img src="images/create_walkauto.png" width="44"><br><b>Automatic sidewalks</b><br>On both sides of the road. When the road changes, they update at the next bake</td>
  </tr>
</table>

### <img src="images/icon_choose.png" width="28" align="center"> Settings

Choosing a sidewalk opens its settings in the window.

To change the shape: [Editing nodes](#nodes).

### <img src="images/icon_add.png" width="28" align="center"> Add

A click on the sidewalk adds a lowered curb: on the road side, across the whole width or on the far side.

---

<a name="street-furniture"></a>
<h2 align="center">Street furniture</h2>

### <img src="images/icon_create.png" width="28" align="center"> Create

Street furniture stands along MaGE's sidewalks, so make the sidewalks first. Then, in the sidewalks category:

<table>
  <tr>
    <td align="center" valign="top" width="225"><img src="images/s_sel.png" width="24" align="center"> <img src="images/s_group.png" width="24" align="center"> <img src="images/s_map.png" width="24" align="center"><br><b>Where</b><br>The roads you chose, a group or the whole map</td>
    <td align="center" valign="top" width="225"><img src="images/s_it.png" width="24" align="center"> <img src="images/s_us.png" width="24" align="center"> <img src="images/s_mix.png" width="24" align="center"><br><b>Style</b><br>Italian, American or both. The default follows the map</td>
    <td align="center" valign="top" width="225"><img src="images/s_plan.png" width="24" align="center"><br><b>Plan</b><br>See it on the ground before you build</td>
    <td align="center" valign="top" width="225"><img src="images/s_bake.png" width="24" align="center"><br><b>Bake</b><br>Everything is baked right away</td>
  </tr>
</table>

The signs are placed to fit the junction: give way, stop, one way, no entry, dead end, speed limit, crosswalks and curves.

---

<a name="infrastructure"></a>
<h2 align="center">Infrastructure</h2>

### <img src="images/icon_create.png" width="28" align="center"> Create and edit

<table>
  <tr>
    <td align="center" valign="top" width="300"><img src="images/create_wall.png" width="44"><br><b>Wall</b><br>Along a spline, or from a ready shape</td>
    <td align="center" valign="top" width="300"><img src="images/create_bridge.png" width="44"><br><b>Bridge</b><br>The ends connect to the road or the ground by themselves. Includes a road for AI cars</td>
    <td align="center" valign="top" width="300"><img src="images/create_tunnel.png" width="44"><br><b>Tunnel</b><br>Like a bridge, and cuts the ground only at its openings</td>
  </tr>
</table>

### <img src="images/icon_choose.png" width="28" align="center"> Settings

Choosing a wall, a bridge or a tunnel opens its settings in the window.

To change the path: [Editing nodes](#nodes).

### <img src="images/icon_add.png" width="28" align="center"> Add

A click on a wall adds a gate down to the ground, or a window.

---

<a name="buildings"></a>
<h2 align="center">Buildings</h2>

### <img src="images/icon_create.png" width="28" align="center"> Create

<table>
  <tr>
    <td align="center" valign="top" width="225"><img src="images/create_rect.png" width="44"><br><b>Rectangle</b><br>Three clicks</td>
    <td align="center" valign="top" width="225"><img src="images/create_poly.png" width="44"><br><b>Free shape</b><br>A click for every corner. A click on the first one, or Enter, closes it</td>
    <td align="center" valign="top" width="225"><img src="images/create_ready.png" width="44"><br><b>Ready building</b><br>One of MaGE's buildings or one you saved</td>
    <td align="center" valign="top" width="225"><img src="images/create_random.png" width="44"><br><b>Random building</b><br>One building from the generator</td>
  </tr>
</table>

For a whole row of buildings: [Building generator](#city).

### <img src="images/icon_choose.png" width="28" align="center"> Edit

**The shape, in the world.** Click the building and drag the balls:

🟡 moves a corner or a wall &nbsp;&nbsp; ⚪ bends a wall or rounds a corner &nbsp;&nbsp; 🟣 adds or removes floors

<table>
  <tr>
    <td width="225"><img src="images/s_move.png" width="24" align="center"> Move precisely with arrows</td>
    <td width="225"><img src="images/s_soft.png" width="24" align="center"> Soft corner</td>
    <td width="225"><img src="images/s_bay.png" width="24" align="center"> Angled faces instead of an arc</td>
    <td width="225"><img src="images/s_cut.png" width="24" align="center"> Divide a wall into parts</td>
  </tr>
  <tr>
    <td><img src="images/s_top.png" width="24" align="center"> Look from above</td>
    <td><img src="images/s_above.png" width="24" align="center"> Change the floors above too</td>
    <td><img src="images/s_mirror.png" width="24" align="center"> Mirror</td>
    <td><img src="images/s_copy.png" width="24" align="center"> Copy the floor's look</td>
  </tr>
</table>

**The look, in the tab.**

Six categories: walls, windows, doors and parkings, roof, stairs and ramps, and models.

The settings apply to what you chose: the whole building, a floor, a wall or a model.

**The plan, on the canvas.** The floor plan, from above, from the front or from the side. Draw and drag right on it with the mouse. <img src="images/btn_plan.png" width="22" align="center"> at the end of the category row opens it.

<table>
  <tr>
    <td align="center" valign="top" width="450"><img src="images/canvas_walls.png" width="367"><br><b>Hollow building</b><br>Check <b>hollow</b>, and the building gets a real space inside that you see through the windows and doors. Draw inner walls to divide it into rooms</td>
    <td align="center" valign="top" width="450"><img src="images/canvas_stairs.png" width="367"><br><b>Stairs</b><br>Drag a rectangle by a wall, and the stairs fill it and go up to the next floor. Straight, U or L, inside or outside the building</td>
  </tr>
  <tr>
    <td align="center" valign="top" width="450"><img src="images/canvas_roof.png" width="367"><br><b>Dividing the roof</b><br>Drag a rectangle from a wall, and the part inside gets its own roof shape: two slopes, four slopes, mansard, one slope or flat</td>
    <td align="center" valign="top" width="450"><img src="images/canvas_parking.png" width="367"><br><b>Parking building</b><br>Check <b>parking building</b>, and the floors open up: low walls and columns. The ramps between the floors are drawn like stairs</td>
  </tr>
</table>

### <img src="images/icon_add.png" width="28" align="center"> Add

A click on a wall adds a door, a parking entrance or a window.

---

<a name="city"></a>
<h2 align="center">Building generator</h2>

<table>
  <tr>
    <td align="center" width="450"><img src="images/street_5.jpg" alt="A street from the generator" width="430"></td>
    <td align="center" width="450"><img src="images/street_6.jpg" alt="A street from the generator" width="430"></td>
  </tr>
  <tr>
    <td align="center" width="450"><img src="images/street_7.jpg" alt="A street from the generator" width="430"></td>
    <td align="center" width="450"><img src="images/street_8.jpg" alt="A street from the generator" width="430"></td>
  </tr>
</table>

### <img src="images/icon_create.png" width="28" align="center"> Create

In the buildings category choose **buildings from the generator**, then:

<table>
  <tr>
    <td align="center" valign="top" width="180"><img src="images/s_sel.png" width="24" align="center"> <img src="images/s_group.png" width="24" align="center"> <img src="images/s_map.png" width="24" align="center"> <img src="images/s_blocks.png" width="24" align="center"><br><b>Where</b><br>The roads you chose, a group, the whole map or blocks you draw</td>
    <td align="center" valign="top" width="180"><img src="images/s_gen.png" width="24" align="center"> <img src="images/s_saved.png" width="24" align="center"> <img src="images/s_both.png" width="24" align="center"><br><b>What</b><br>From the generator, buildings you saved or both</td>
    <td align="center" valign="top" width="180"><img src="images/s_gaps.png" width="24" align="center"> <img src="images/s_touch.png" width="24" align="center"><br><b>Density</b><br>With gaps or touching</td>
    <td align="center" valign="top" width="180"><img src="images/s_round.png" width="24" align="center"> <img src="images/s_flat.png" width="24" align="center"> <img src="images/s_breaks.png" width="24" align="center"><br><b>Front</b><br>Curved along the street, straight or with breaks</td>
    <td align="center" valign="top" width="180"><img src="images/s_door.png" width="24" align="center"> <img src="images/s_any.png" width="24" align="center"><br><b>Side to the street</b><br>The door side or any side</td>
  </tr>
</table>

See the plan on the ground before you bake. Another **plan number** gives another plan. When drawing blocks, Ctrl takes the whole block inside the sidewalks.

### <img src="images/icon_choose.png" width="28" align="center"> Settings

<img src="images/city.png" width="325" align="right">

In the city tab, choose which styles the generator uses. There are five kinds: rural, residential, commercial, industrial and high-rise. At first, only the classic style is on in each kind.

- You can copy a style and change it, or make a new one
- Every build is kept as a group, so you can build it again in another style or delete it
- Every building made can be edited on its own, like [any other building](#buildings)

<br clear="right">

---

<a name="objects"></a>
<h2 align="center">Objects [BETA]</h2>

### <img src="images/icon_create.png" width="28" align="center"> Create

<table>
  <tr>
    <td align="center" valign="top" width="225"><img src="images/create_fence.png" width="44"><br><b>Fence</b><br>A spline. Every post stands on the ground under it</td>
    <td align="center" valign="top" width="225"><img src="images/create_deck.png" width="44"><br><b>Gas station</b><br>A roof on columns: a rectangle in three clicks or a free outline</td>
    <td align="center" valign="top" width="225"><img src="images/create_stairs.png" width="44"><br><b>Stairs</b><br>A click at the bottom, a click at the top. Straight, U or L</td>
    <td align="center" valign="top" width="225"><img src="images/create_shape.png" width="44"><br><b>Shape</b><br>A click for the middle, a click for the size, a click for the height</td>
  </tr>
</table>

### <img src="images/icon_choose.png" width="28" align="center"> Edit

Every kind has its own settings, and a drawing in the window that shows every change:

<table>
  <tr>
    <td align="center" valign="top" width="450"><img src="images/obj_fence.png" width="367"><br><b>Fence</b><br>Draw the lines between two posts: height, thickness, straight or curved. Set the height of the posts and the distance between them. There are ready styles, and you can save your own</td>
    <td align="center" valign="top" width="450"><img src="images/obj_deck.png" width="367"><br><b>Gas station</b><br>Change the shape of the roof: drag corners and round the sides. Place the columns in rows, along the edge, at the corners or one by one, and add a railing</td>
  </tr>
  <tr>
    <td align="center" valign="top" width="450"><img src="images/obj_stairs.png" width="367"><br><b>Stairs</b><br>Choose straight, U or L, and a style: sloped underside, solid to the ground, wood or metal. Set the width, length, height and step height, and a railing on one side or both</td>
    <td align="center" valign="top" width="450"><img src="images/obj_shape.png" width="367"><br><b>Shape</b><br>Choose a base: circle, ellipse, rectangle or polygon. Drag the points on the side to make it wider or narrower at any height, for example a vase, a column or a dome</td>
  </tr>
</table>

Every part of an object has its own texture, and you can place copies of the object. After a change, <img src="images/btn_build.png" width="22" align="center"> saves it and updates all the copies.

### <img src="images/icon_add.png" width="28" align="center"> Add

A click on a railing makes an opening in it.

---

<h2 align="center">Library and sharing</h2>

### Your models

Put a DAE file in `art/shapes/mage/objects/` in the user folder, and in the library tab choose what kind it is, for example a balcony or an air conditioner. It is kept for every map.

**make a pack** packs objects for sharing. Put `art/shapes/mage/packs/` in a zip file in the mods folder.

### Moving buildings to another map

- **As a skeleton:** with all the settings, to keep working on it with MaGE
- **As a DAE:** a ready file with its materials and a prefab, works without MaGE too

---

<h2 align="center">What is saved, and where</h2>

The files `mage_store.json` and `mage_objects.json` in `levels/<map>/art/shapes/mage/` are the source of everything you built. **Don't delete them: without them you can't edit.**

When you publish a map, the people who download it don't need MaGE.

---

## Languages

The tool is translated into 14 languages and follows the game's language.

> **The translations are machine-translated and haven't been checked by native speakers.** Found a wrong text? Open an Issue. Even a one-line fix helps.

---

## Credits

The geometry was originally written in Python by **rtacyyv**.

**AI use:** translating the geometry algorithms from Python to Lua was done with AI.

---

## License

[AGPL-3.0](https://www.gnu.org/licenses/agpl-3.0.html)
