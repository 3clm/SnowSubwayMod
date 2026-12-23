#ifndef SNOW_IL2CPP_H
#define SNOW_IL2CPP_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uintptr_t il2cpp_array_size_t;

typedef struct Il2CppClass Il2CppClass;
typedef struct Il2CppObject Il2CppObject;
typedef struct Il2CppString Il2CppString;
typedef struct Il2CppArray Il2CppArray;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppType Il2CppType;
typedef struct FieldInfo FieldInfo;
typedef struct MethodInfo MethodInfo;

typedef void (*Il2CppMethodPointer)(void);

/* ABI-stable prefix of UnityEngine IL2CPP objects (arm64, 2019-2022). */
struct Il2CppObject {
    void *klass;
    void *monitor;
};

struct Il2CppString {
    Il2CppObject object;
    int32_t length;
    uint16_t chars[];
};

struct Il2CppArray {
    Il2CppObject object;
    void *bounds;
    il2cpp_array_size_t max_length;
};

/* Only methodPointer is accessed; it is the first member in every IL2CPP
   metadata version from 2018 through 2022+. */
struct MethodInfo {
    Il2CppMethodPointer methodPointer;
};

typedef struct snow_il2cpp_api {
    const Il2CppDomain *(*domain_get)(void);
    const Il2CppAssembly **(*domain_get_assemblies)(const Il2CppDomain *, size_t *);
    const Il2CppImage *(*assembly_get_image)(const Il2CppAssembly *);
    size_t (*image_get_class_count)(const Il2CppImage *);
    const Il2CppClass *(*image_get_class)(const Il2CppImage *, size_t);
    const char *(*class_get_name)(const Il2CppClass *);
    const char *(*class_get_namespace)(const Il2CppClass *);
    const MethodInfo *(*class_get_methods)(const Il2CppClass *, void **);
    const char *(*method_get_name)(const MethodInfo *);
    uint32_t (*method_get_param_count)(const MethodInfo *);
    const FieldInfo *(*class_get_fields)(const Il2CppClass *, void **);
    const char *(*field_get_name)(const FieldInfo *);
    const Il2CppType *(*field_get_type)(const FieldInfo *);
    const char *(*type_get_name)(const Il2CppType *);
    bool (*field_is_static)(const FieldInfo *);
    void (*field_get_value)(Il2CppObject *, const FieldInfo *, void *);
    void (*field_set_value)(Il2CppObject *, const FieldInfo *, void *);
    void (*field_static_get_value)(const FieldInfo *, void *);
    void (*field_static_set_value)(const FieldInfo *, void *);
    Il2CppObject *(*object_new)(const Il2CppClass *);
    const Il2CppClass *(*object_get_class)(const Il2CppObject *);
    Il2CppObject *(*runtime_invoke)(const MethodInfo *, void *, void **, Il2CppObject **);
    Il2CppString *(*string_new)(const char *);
    int32_t (*string_length)(const Il2CppString *);
    const uint16_t *(*string_chars)(const Il2CppString *);
    il2cpp_array_size_t (*array_length)(Il2CppArray *);
    void *(*array_get_element)(Il2CppArray *, il2cpp_array_size_t);
    const Il2CppType *(*class_get_type)(const Il2CppClass *);
    Il2CppObject *(*type_get_object)(const Il2CppType *);
    void (*il2cpp_free)(void *);
} snow_il2cpp_api;

extern snow_il2cpp_api snow_api;

typedef bool (*snow_class_visitor)(const Il2CppClass *klass, void *ctx);
typedef void (*snow_instance_visitor)(Il2CppObject *obj, const Il2CppClass *klass, void *ctx);

bool snow_il2cpp_resolve(void);
bool snow_il2cpp_ready(void);
void snow_il2cpp_each_class(snow_class_visitor visitor, void *ctx);
void snow_il2cpp_each_unity_instance(snow_instance_visitor visitor, void *ctx);

MethodInfo *snow_il2cpp_find_method(const char *class_hint, const char *ns_hint,
                                    const char *method_name, int param_count);
FieldInfo *snow_il2cpp_find_field(const char *class_hint, const char *field_name);
Il2CppMethodPointer snow_il2cpp_hook_method(const char *class_hint, const char *method_name,
                                            int param_count, void *replacement);
size_t snow_il2cpp_hook_all_named(const char *class_hint, const char *method_name,
                                  int param_count, void *replacement,
                                  Il2CppMethodPointer **out_originals, size_t max_originals);
size_t snow_il2cpp_sweep_pointer(void *from, void *to);

char *snow_utf8_from_il2cpp(const Il2CppString *str);
Il2CppString *snow_il2cpp_string(const char *utf8);
void snow_lower_ascii(char *s);

#ifdef __cplusplus
}
#endif

#endif /* SNOW_IL2CPP_H */
