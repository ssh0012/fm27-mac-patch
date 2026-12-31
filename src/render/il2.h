// Minimal IL2CPP runtime access from native code (GameAssembly exports).
#pragma once
#include <dlfcn.h>
#include <stdio.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <string.h>
typedef void Il2Class; typedef void Il2Image; typedef void Il2Obj; typedef void Il2Field; typedef void Il2Type; typedef void Il2Str; typedef void Il2Asm; typedef void Il2Dom; typedef void Il2Exc; typedef void Il2Prop;
typedef struct Il2Method { void *ptr; } Il2Method; // methodPointer is the first field
#define IL2_LIST(X) \
 X(Il2Dom*, domain_get, (void)) X(Il2Asm**, domain_get_assemblies, (const Il2Dom*, size_t*)) X(Il2Image*, assembly_get_image, (const Il2Asm*)) \
 X(const char*, image_get_name, (const Il2Image*)) X(size_t, image_get_class_count, (const Il2Image*)) X(Il2Class*, image_get_class, (const Il2Image*, size_t)) \
 X(Il2Class*, class_from_name, (const Il2Image*, const char*, const char*)) X(const char*, class_get_name, (Il2Class*)) X(const char*, class_get_namespace, (Il2Class*)) \
 X(Il2Class*, class_get_declaring_type, (Il2Class*)) X(Il2Class*, class_get_parent, (Il2Class*)) X(Il2Class*, class_get_nested_types, (Il2Class*, void**)) \
 X(const Il2Method*, class_get_methods, (Il2Class*, void**)) X(const Il2Method*, class_get_method_from_name, (Il2Class*, const char*, int)) X(Il2Field*, class_get_fields, (Il2Class*, void**)) \
 X(Il2Field*, class_get_field_from_name, (Il2Class*, const char*)) X(const Il2Type*, class_get_type, (Il2Class*)) X(int, class_is_enum, (const Il2Class*)) X(int, class_is_valuetype, (const Il2Class*)) \
 X(int32_t, class_instance_size, (Il2Class*)) X(int32_t, class_value_size, (Il2Class*, uint32_t*)) \
 X(const char*, method_get_name, (const Il2Method*)) X(uint32_t, method_get_param_count, (const Il2Method*)) X(const Il2Type*, method_get_param, (const Il2Method*, uint32_t)) X(const char*, method_get_param_name, (const Il2Method*, uint32_t)) \
 X(const Il2Type*, method_get_return_type, (const Il2Method*)) X(uint32_t, method_get_flags, (const Il2Method*, uint32_t*)) X(char*, type_get_name, (const Il2Type*)) X(Il2Obj*, type_get_object, (const Il2Type*)) \
 X(const char*, field_get_name, (Il2Field*)) X(int, field_get_flags, (Il2Field*)) X(size_t, field_get_offset, (Il2Field*)) X(const Il2Type*, field_get_type, (Il2Field*)) \
 X(void, field_get_value, (Il2Obj*, Il2Field*, void*)) X(void, field_set_value, (Il2Obj*, Il2Field*, void*)) X(void, field_static_get_value, (Il2Field*, void*)) X(void, field_static_set_value, (Il2Field*, void*)) \
 X(Il2Obj*, runtime_invoke, (const Il2Method*, void*, void**, Il2Exc**)) X(void*, resolve_icall, (const char*)) X(void*, thread_current, (void)) X(void*, thread_attach, (Il2Dom*)) \
 X(Il2Class*, object_get_class, (Il2Obj*)) X(void*, object_unbox, (Il2Obj*)) X(Il2Obj*, object_new, (const Il2Class*)) X(Il2Obj*, value_box, (Il2Class*, void*)) X(uint32_t, array_length, (void*)) X(void*, array_new, (Il2Class*, uintptr_t)) \
 X(Il2Str*, string_new, (const char*)) X(int32_t, string_length, (Il2Str*)) X(uint16_t*, string_chars, (Il2Str*)) X(uintptr_t, gchandle_new, (Il2Obj*, int)) X(uintptr_t, gchandle_new_weakref, (Il2Obj*, int)) X(Il2Obj*, gchandle_get_target, (uintptr_t)) X(void, gchandle_free, (uintptr_t)) \
 X(void, free, (void*)) X(void, runtime_class_init, (Il2Class*)) X(void, format_exception, (const Il2Exc*, char*, int)) X(int, class_is_generic, (const Il2Class*))
#define X(r, n, a) static r (*il2cpp_##n) a;
IL2_LIST(X)
#undef X
static int il2_load(void) {
    static int ok = -1; if (ok >= 0) return ok;
    void *h = NULL;   // GameAssembly is loaded RTLD_LOCAL: find its handle by path
    for (uint32_t i = 0; i < _dyld_image_count(); i++) if (strstr(_dyld_get_image_name(i), "/GameAssembly.dylib")) h = dlopen(_dyld_get_image_name(i), RTLD_NOLOAD | RTLD_LAZY);
    if (!h) return 0; // not loaded yet
    ok = 1;
#define X(r, n, a) il2cpp_##n = (r (*) a)dlsym(h, "il2cpp_" #n); if (!il2cpp_##n) { ok = 0; fprintf(stderr, "il2cpp_%s missing\n", #n); }
    IL2_LIST(X)
#undef X
    if (!ok) ok = -1;
    return ok == 1;
}
static Il2Class *il2_class(const char *img, const char *ns, const char *name) { // img without .dll; NULL = any
    size_t n = 0; Il2Asm **as = il2cpp_domain_get_assemblies(il2cpp_domain_get(), &n);
    for (size_t i = 0; i < n; i++) { Il2Image *im = il2cpp_assembly_get_image(as[i]); const char *in = il2cpp_image_get_name(im);
        if (img && strncmp(in, img, strlen(img))) continue;
        Il2Class *c = il2cpp_class_from_name(im, ns, name); if (c) return c; }
    return NULL;
}
