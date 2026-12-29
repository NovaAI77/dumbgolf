import bpy, sys
src, dst, target = sys.argv[-3], sys.argv[-2], int(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
(bpy.ops.import_scene.fbx if src.lower().endswith('.fbx') else bpy.ops.import_scene.gltf)(filepath=src)
ob = next(o for o in bpy.data.objects if o.type == 'MESH')
bpy.context.view_layer.objects.active = ob
tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
m = ob.modifiers.new('d', 'DECIMATE'); m.ratio = min(1.0, target / tris)
bpy.ops.object.modifier_apply(modifier='d')
for im in bpy.data.images:
    if im.size[0] > 2048:
        im.scale(2048, 2048)
print('tris', tris, '->', sum(len(p.vertices) - 2 for p in ob.data.polygons), 'images', [(i.name, tuple(i.size)) for i in bpy.data.images])
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_image_format='JPEG', export_jpeg_quality=88)
