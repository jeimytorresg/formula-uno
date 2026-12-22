"""Genera los modelos low-poly de la app (circuitos y pilotos) en formato .glb.

Uso (desde la raíz del proyecto):

    blender --background --python tools/blender/make_assets.py -- mobile/assets/models
    blender --background --python tools/blender/make_assets.py -- mobile/assets/models --preview preview.png

Sin dependencias fuera de Blender. Es determinista: el mismo script produce los
mismos modelos (las posiciones "aleatorias" usan una semilla fija).
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

# ----------------------------------------------------------------- utilidades

PALETTE = {
    # nombre: (rgb, rugosidad, metal)
    "asphalt": ((0.06, 0.06, 0.07), 0.9, 0.0),
    "curb_red": ((0.75, 0.05, 0.05), 0.7, 0.0),
    "curb_white": ((0.9, 0.9, 0.9), 0.7, 0.0),
    "sand": ((0.86, 0.74, 0.48), 0.95, 0.0),
    "sand_dark": ((0.78, 0.6, 0.32), 0.95, 0.0),
    "desert": ((0.90, 0.58, 0.28), 0.95, 0.0),
    "water": ((0.10, 0.42, 0.75), 0.2, 0.0),
    "grass": ((0.22, 0.5, 0.2), 0.95, 0.0),
    "pine": ((0.08, 0.32, 0.15), 0.9, 0.0),
    "trunk": ((0.35, 0.22, 0.1), 0.9, 0.0),
    "leaf": ((0.15, 0.55, 0.2), 0.8, 0.0),
    "rock": ((0.45, 0.45, 0.48), 0.9, 0.0),
    "snow": ((0.95, 0.97, 1.0), 0.8, 0.0),
    "cactus": ((0.2, 0.5, 0.25), 0.8, 0.0),
    "lamp": ((1.0, 0.85, 0.3), 0.3, 0.0),
    "dark": ((0.05, 0.05, 0.06), 0.5, 0.0),
    "visor": ((0.02, 0.03, 0.08), 0.15, 0.6),
    "skin": ((0.85, 0.65, 0.5), 0.8, 0.0),
    "suit_red": ((0.8, 0.05, 0.05), 0.6, 0.0),
    "suit_blue": ((0.05, 0.2, 0.75), 0.6, 0.0),
    "trim_white": ((0.92, 0.92, 0.92), 0.6, 0.0),
    "trim_yellow": ((0.95, 0.8, 0.1), 0.6, 0.0),
    "helmet_white": ((0.92, 0.92, 0.94), 0.3, 0.1),
    "helmet_black": ((0.05, 0.05, 0.06), 0.3, 0.2),
}

_materials = {}


def material(name):
    if name not in _materials:
        rgb, rough, metal = PALETTE[name]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = (*rgb, 1)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        m.diffuse_color = (*rgb, 1)
        _materials[name] = m
    return _materials[name]


class Builder:
    """Acumula geometría en un solo mesh con un índice de material por cara."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.slots = []

    def _mi(self, mat):
        if mat not in self.slots:
            self.slots.append(mat)
        return self.slots.index(mat)

    def _tag(self, verts, mat):
        index = self._mi(mat)
        for face in {f for v in verts for f in v.link_faces}:
            face.material_index = index

    def _place(self, verts, center, rot=(0, 0, 0)):
        matrix = Euler([math.radians(a) for a in rot], "XYZ").to_matrix().to_4x4()
        bmesh.ops.rotate(self.bm, verts=verts, cent=(0, 0, 0), matrix=matrix)
        bmesh.ops.translate(self.bm, verts=verts, vec=center)

    def box(self, center, size, mat, rot=(0, 0, 0), top=1.0, front=1.0):
        """Caja. `top` estrecha/ensancha la cara superior; `front` la cara +Y."""
        verts = bmesh.ops.create_cube(self.bm, size=1.0)["verts"]
        for v in verts:
            if v.co.z > 0:
                v.co.x *= top
                v.co.y *= top
            if v.co.y > 0:
                v.co.x *= front
                v.co.z *= front
            v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        self._place(verts, center, rot)
        self._tag(verts, mat)

    def cone(self, center, r_bottom, r_top, height, mat, seg=8, rot=(0, 0, 0)):
        verts = bmesh.ops.create_cone(
            self.bm, cap_ends=True, segments=seg,
            radius1=r_bottom, radius2=r_top, depth=height,
        )["verts"]
        self._place(verts, center, rot)
        self._tag(verts, mat)

    def sphere(self, center, radius, mat, scale=(1, 1, 1), u=8, v=6, rot=(0, 0, 0)):
        verts = bmesh.ops.create_uvsphere(
            self.bm, u_segments=u, v_segments=v, radius=radius
        )["verts"]
        for vert in verts:
            vert.co = Vector((vert.co.x * scale[0], vert.co.y * scale[1], vert.co.z * scale[2]))
        self._place(verts, center, rot)
        self._tag(verts, mat)

    def quad(self, a, b, c, d, mat):
        """Cara plana; si queda mirando hacia abajo se invierte."""
        face = self.bm.faces.new([self.bm.verts.new(p) for p in (a, b, c, d)])
        face.normal_update()
        if face.normal.z < 0:
            face.normal_flip()
        face.material_index = self._mi(mat)

    def build(self, location=(0, 0, 0)):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for slot in self.slots:
            mesh.materials.append(material(slot))
        for polygon in mesh.polygons:
            polygon.use_smooth = False
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = location
        bpy.context.scene.collection.objects.link(obj)
        return obj


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# ------------------------------------------------------------------ circuitos

BASE_RADIUS = 3.0
BASE_TOP = 0.2
ROAD_Z = BASE_TOP + 0.015


def track_points(phase, stretch, count=48):
    """Circuito cerrado: óvalo deformado. `phase` cambia la forma de cada pista."""
    points = []
    for i in range(count):
        t = 2 * math.pi * i / count
        r = 1.0 + 0.16 * math.sin(2 * t + phase) + 0.1 * math.cos(3 * t - phase)
        points.append((1.75 * stretch * r * math.cos(t), 1.25 * r * math.sin(t)))
    return points


def dense_polyline(points, per_segment=4):
    out = []
    for i, p in enumerate(points):
        q = points[(i + 1) % len(points)]
        for k in range(per_segment):
            f = k / per_segment
            out.append((p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f))
    return out


def distance_to_track(x, y, dense):
    return min(math.hypot(x - px, y - py) for px, py in dense)


def add_track(b, points, width=0.5):
    n = len(points)
    for i in range(n):
        p, q, r = points[i], points[(i + 1) % n], points[(i - 1) % n]
        nxt = points[(i + 2) % n]

        def edges(prev, cur, nex):
            tx, ty = nex[0] - prev[0], nex[1] - prev[1]
            length = math.hypot(tx, ty) or 1
            return (-ty / length, tx / length)

        n0 = edges(r, p, q)
        n1 = edges(p, q, nxt)
        half = width / 2
        curb = 0.09

        def at(point, normal, offset):
            return (point[0] + normal[0] * offset, point[1] + normal[1] * offset, ROAD_Z)

        b.quad(at(p, n0, half), at(q, n1, half), at(q, n1, -half), at(p, n0, -half), "asphalt")
        # Pianos rojo/blanco alternos a ambos lados.
        mat = "curb_red" if i % 2 == 0 else "curb_white"
        z = ROAD_Z + 0.004
        for sign in (1, -1):
            a0, a1 = sign * half, sign * (half + curb)
            b.quad(
                (*at(p, n0, a0)[:2], z), (*at(q, n1, a0)[:2], z),
                (*at(q, n1, a1)[:2], z), (*at(p, n0, a1)[:2], z), mat,
            )
    # Línea de salida/meta.
    p, q = points[0], points[1]
    angle = math.degrees(math.atan2(q[1] - p[1], q[0] - p[0]))
    b.box((p[0], p[1], ROAD_Z + 0.008), (0.07, width, 0.01), "curb_white", rot=(0, 0, angle))


def scatter(rng, count, dense, min_track=0.55, radius=2.6, min_gap=0.0, taken=None):
    taken = taken if taken is not None else []
    spots, tries = [], 0
    while len(spots) < count and tries < 4000:
        tries += 1
        a = rng.uniform(0, 2 * math.pi)
        d = math.sqrt(rng.uniform(0.05, 1)) * radius
        x, y = d * math.cos(a), d * math.sin(a)
        if distance_to_track(x, y, dense) < min_track:
            continue
        if any(math.hypot(x - tx, y - ty) < max(min_gap, 0.35) for tx, ty in taken):
            continue
        spots.append((x, y))
        taken.append((x, y))
    return spots


def base_slab(b, top_mat):
    b.cone((0, 0, BASE_TOP / 2), BASE_RADIUS, BASE_RADIUS, BASE_TOP, top_mat, seg=10)
    b.cone((0, 0, -0.05), BASE_RADIUS * 0.96, BASE_RADIUS * 0.9, 0.1, "dark", seg=10)


def palm(b, x, y, rng):
    h = rng.uniform(0.55, 0.8)
    lean = rng.uniform(-8, 8)
    b.cone((x, y, BASE_TOP + h / 2), 0.06, 0.04, h, "trunk", seg=5, rot=(lean, 0, 0))
    top = (x, y, BASE_TOP + h)
    for k in range(5):
        angle = k * 72 + rng.uniform(-10, 10)
        dx, dy = math.cos(math.radians(angle)), math.sin(math.radians(angle))
        b.box(
            (top[0] + dx * 0.17, top[1] + dy * 0.17, top[2] - 0.02),
            (0.36, 0.09, 0.015), "leaf", rot=(0, 18, angle),
        )


def lighthouse(b, x, y):
    z = BASE_TOP
    for i, mat in enumerate(["curb_red", "curb_white", "curb_red", "curb_white"]):
        r = 0.2 - i * 0.02
        b.cone((x, y, z + 0.2 * i + 0.1), r, r - 0.02, 0.2, mat, seg=8)
    b.cone((x, y, z + 0.84), 0.2, 0.2, 0.05, "dark", seg=8)
    b.cone((x, y, z + 0.93), 0.09, 0.09, 0.13, "lamp", seg=6)
    b.cone((x, y, z + 1.08), 0.15, 0.0, 0.17, "curb_red", seg=8)


def pine(b, x, y, rng):
    s = rng.uniform(0.8, 1.25)
    b.cone((x, y, BASE_TOP + 0.07 * s), 0.04, 0.04, 0.14 * s, "trunk", seg=5)
    b.cone((x, y, BASE_TOP + 0.3 * s), 0.2 * s, 0.0, 0.34 * s, "pine", seg=7)
    b.cone((x, y, BASE_TOP + 0.5 * s), 0.15 * s, 0.0, 0.3 * s, "pine", seg=7)


def mountain(b, x, y, radius, height):
    b.cone((x, y, BASE_TOP + height / 2), radius, 0.0, height, "rock", seg=6)
    cap = height * 0.4
    b.cone((x, y, BASE_TOP + height - cap / 2), radius * 0.4, 0.0, cap, "snow", seg=6)


def cactus(b, x, y, rng):
    h = rng.uniform(0.35, 0.55)
    b.cone((x, y, BASE_TOP + h / 2), 0.055, 0.055, h, "cactus", seg=6)
    b.cone((x, y, BASE_TOP + h), 0.055, 0.0, 0.05, "cactus", seg=6)
    for sign in (-1, 1):
        zz = BASE_TOP + h * rng.uniform(0.4, 0.6)
        b.box((x + sign * 0.09, y, zz), (0.16, 0.05, 0.05), "cactus")
        b.box((x + sign * 0.165, y, zz + 0.07), (0.05, 0.05, 0.17), "cactus")


def rock(b, x, y, rng, mat="rock"):
    s = rng.uniform(0.09, 0.2)
    b.sphere((x, y, BASE_TOP + s * 0.4), s, mat, scale=(1, rng.uniform(0.7, 1.1), 0.7), u=5, v=4)


def dune(b, x, y, rng):
    s = rng.uniform(0.35, 0.6)
    b.sphere((x, y, BASE_TOP - 0.02), s, "sand_dark", scale=(1.3, 0.9, 0.35), u=8, v=4,
             rot=(0, 0, rng.uniform(0, 180)))


def build_costa():
    rng = random.Random(11)
    b = Builder("track_costa")
    base_slab(b, "sand")
    # Mar en el lado izquierdo, con una pequeña espuma.
    # Las esquinas quedan a menos de 2.85 del centro (radio inscrito de la base).
    b.box((-2.125, 0, BASE_TOP + 0.005), (0.85, 2.4, 0.02), "water")
    b.box((-1.7, 0, BASE_TOP + 0.015), (0.06, 2.4, 0.01), "curb_white")
    pts = track_points(0.4, 0.85)
    dense = dense_polyline(pts)
    add_track(b, pts)
    taken = []
    lighthouse(b, 1.9, 1.7)
    taken.append((1.9, 1.7))
    for x, y in scatter(rng, 7, dense, radius=2.5, taken=taken):
        if x > -1.55:
            palm(b, x, y, rng)
    for x, y in scatter(rng, 4, dense, radius=2.5, taken=taken):
        if x > -1.6:
            rock(b, x, y, rng, "sand_dark")
    return b.build()


def build_montana():
    rng = random.Random(23)
    b = Builder("track_montana")
    base_slab(b, "grass")
    pts = track_points(1.7, 0.9)
    dense = dense_polyline(pts)
    add_track(b, pts)
    taken = []
    for x, y, r, h in [(-1.2, 2.0, 0.85, 1.35), (0.5, 2.25, 0.7, 1.0), (1.9, 1.5, 0.75, 1.15),
                       (-2.2, 0.6, 0.6, 0.85)]:
        if distance_to_track(x, y, dense) > 0.9:
            mountain(b, x, y, r, h)
            taken.append((x, y))
    for x, y in scatter(rng, 14, dense, radius=2.6, taken=taken, min_gap=0.4):
        pine(b, x, y, rng)
    for x, y in scatter(rng, 3, dense, radius=2.5, taken=taken):
        rock(b, x, y, rng)
    return b.build()


def build_desierto():
    rng = random.Random(37)
    b = Builder("track_desierto")
    base_slab(b, "desert")
    pts = track_points(3.1, 1.0)
    dense = dense_polyline(pts)
    add_track(b, pts)
    taken = []
    for x, y in scatter(rng, 3, dense, min_track=0.9, radius=2.5, taken=taken, min_gap=0.9):
        dune(b, x, y, rng)
    for x, y in scatter(rng, 7, dense, radius=2.6, taken=taken, min_gap=0.4):
        cactus(b, x, y, rng)
    for x, y in scatter(rng, 5, dense, radius=2.6, taken=taken):
        rock(b, x, y, rng, "sand_dark")
    return b.build()


# -------------------------------------------------------------------- pilotos


def build_driver(name, suit, trim, helmet, shoulders, fin):
    b = Builder(name)
    # Botas y piernas.
    for sx in (-1, 1):
        b.box((sx * 0.1, 0.03, 0.06), (0.13, 0.28, 0.12), "dark")
        b.box((sx * 0.1, 0, 0.52), (0.15, 0.15, 0.82), suit)
    # Torso con franja y cinturón.
    b.box((0, 0, 1.19), (shoulders, 0.27, 0.56), suit, top=1.12)
    b.box((0, 0.001, 1.33), (shoulders + 0.01, 0.275, 0.07), trim)
    b.box((0, 0, 0.93), (0.36, 0.26, 0.06), "dark")
    # Brazos y guantes.
    for sx in (-1, 1):
        arm_x = sx * (shoulders / 2 + 0.07)
        b.box((arm_x, 0, 1.12), (0.12, 0.13, 0.6), suit, rot=(0, sx * 7, 0))
        b.box((arm_x + sx * 0.04, 0, 0.8), (0.12, 0.13, 0.1), "dark")
    # Cuello y casco.
    b.cone((0, 0, 1.52), 0.07, 0.07, 0.08, "skin", seg=6)
    b.sphere((0, 0, 1.68), 0.185, helmet, scale=(1, 1.1, 1.0), u=8, v=6)
    b.box((0, 0.13, 1.69), (0.27, 0.12, 0.075), "visor", front=1.0)
    b.box((0, 0, 1.86), (0.05, 0.32, 0.02), trim)
    if fin:
        b.box((0, -0.12, 1.87), (0.03, 0.2, 0.1), trim, top=0.8)
    return b.build()


def build_driver_a():
    return build_driver("driver_a", "suit_red", "trim_white", "helmet_white", 0.5, fin=False)


def build_driver_b():
    return build_driver("driver_b", "suit_blue", "trim_yellow", "helmet_black", 0.58, fin=True)


# ------------------------------------------------------------------ exportar

BUILDERS = {
    "track_costa": build_costa,
    "track_montana": build_montana,
    "track_desierto": build_desierto,
    "driver_a": build_driver_a,
    "driver_b": build_driver_b,
}


def export_glb(obj, path):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True,
        export_apply=True, export_yup=True, export_cameras=False, export_lights=False,
    )


def preview(objs, path):
    scene = bpy.context.scene
    engines = [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    scene.render.engine = next((e for e in engines if "EEVEE" in e), "BLENDER_WORKBENCH")
    scene.render.resolution_x, scene.render.resolution_y = 1500, 600
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs["Color"].default_value = (0.1, 0.11, 0.14, 1)
    scene.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scene.collection.objects.link(sun)
    if len(objs) == 1:  # vista cercana de un solo modelo (depuración)
        scene.render.resolution_x, scene.render.resolution_y = 900, 700
        solo = objs[0]
        solo.rotation_euler = (0, 0, math.radians(-25))
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = 8 if solo.name.startswith("track") else 3
        cam.location = (0, -10, 7 if solo.name.startswith("track") else 1.5)
        cam.rotation_euler = (math.radians(60 if solo.name.startswith("track") else 85), 0, 0)
        scene.collection.objects.link(cam)
        scene.camera = cam
        scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        return
    # Circuitos en fila; pilotos a la derecha.
    x = -9.5
    for obj in objs:
        if obj.name.startswith("track"):
            obj.location = (x, 0, 0)
            obj.rotation_euler = (0, 0, math.radians(-20))
            x += 6.4
    for obj in objs:
        if obj.name.startswith("driver"):
            obj.location = (x + 0.5, 0, 0)
            obj.scale = (2, 2, 2)
            x += 1.8
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 29
    cam.location = (0.5, -16, 14)
    cam.rotation_euler = Vector((0, 0, 0.5)).to_track_quat("-Z", "Y").to_euler()
    cam.rotation_euler = (math.radians(55), 0, 0)
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not args:
        sys.exit("uso: blender --background --python make_assets.py -- <carpeta_salida> [--preview img.png]")
    for leftover in list(bpy.data.objects):  # escena por defecto de Blender (cubo, luz, cámara)
        bpy.data.objects.remove(leftover, do_unlink=True)
    out_dir = os.path.abspath(args[0])
    os.makedirs(out_dir, exist_ok=True)
    preview_path = os.path.abspath(args[args.index("--preview") + 1]) if "--preview" in args else None

    only = args[args.index("--only") + 1] if "--only" in args else None
    built = {}
    for name, builder in BUILDERS.items():
        if only and name != only:
            continue
        obj = builder()
        export_glb(obj, os.path.join(out_dir, name + ".glb"))
        built[name] = obj
        print(f"{name}: {triangles(obj)} triángulos, {len(obj.data.materials)} materiales")
    if preview_path:
        preview(list(built.values()), preview_path)


main()
