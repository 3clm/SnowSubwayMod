#include "snow_il2cpp.h"

#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if __has_include("snow_symbols.h")
#include "snow_symbols.h"
#else
#define SNOW_HAS_PINNED_SYMBOLS 0
#endif

#ifndef SNOW_HAS_PINNED_SYMBOLS
#define SNOW_HAS_PINNED_SYMBOLS 0
#endif

snow_il2cpp_api snow_api;
static bool s_resolved = false;

#define SNOW_API_ENTRY(name) \
    do { \
        snow_api.name = (typeof(snow_api.name))snow_resolve_symbol("il2cpp_" #name); \
        if (!snow_api.name) return false; \
    } while (0)

static void *snow_image_header_for_symbol(const char *name, uintptr_t *out_slide,
                                          const struct mach_header_64 **out_header)
{
    uint32_t count = _dyld_image_count();
    size_t wanted = strlen(name);
    if (wanted && name[0] == '_') {
        name++;
        wanted--;
    }

    for (uint32_t i = 0; i < count; i++) {
        const struct mach_header *mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        const struct mach_header_64 *hdr = (const struct mach_header_64 *)mh;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const uint8_t *base = (const uint8_t *)hdr;
        const uint8_t *cmd = base + sizeof(struct mach_header_64);

        uint64_t linkedit_vm = 0;
        uint64_t linkedit_off = 0;
        uint32_t linkedit_size = 0;
        struct symtab_command symtab = {0};
        bool has_symtab = false;

        for (uint32_t j = 0; j < hdr->ncmds; j++) {
            const struct load_command *lc = (const struct load_command *)cmd;
            if (lc->cmdsize < sizeof(struct load_command)) break;
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__LINKEDIT") == 0) {
                    linkedit_vm = seg->vmaddr;
                    linkedit_off = seg->fileoff;
                    linkedit_size = seg->filesize;
                }
            } else if (lc->cmd == LC_SYMTAB) {
                symtab = *(const struct symtab_command *)lc;
                has_symtab = true;
            }
            cmd += lc->cmdsize;
        }

        if (!has_symtab || !linkedit_size) continue;
        if (symtab.symoff < linkedit_off ||
            (symtab.symoff - linkedit_off) + symtab.nsyms * sizeof(struct nlist_64) > linkedit_size)
            continue;
        if (symtab.stroff < linkedit_off ||
            (symtab.stroff - linkedit_off) + symtab.strsize > linkedit_size)
            continue;

        const uint8_t *sym_vm = base + slide + linkedit_vm + (symtab.symoff - linkedit_off);
        const uint8_t *str_vm = base + slide + linkedit_vm + (symtab.stroff - linkedit_off);
        const struct nlist_64 *nl = (const struct nlist_64 *)sym_vm;

        for (uint32_t k = 0; k < symtab.nsyms; k++) {
            if ((nl[k].n_type & N_STAB) != 0) continue;
            if ((nl[k].n_type & N_TYPE) == N_UNDF) continue;
            if (nl[k].n_un.n_strx >= symtab.strsize) continue;
            const char *symname = (const char *)(str_vm + nl[k].n_un.n_strx);
            if (symname[0] == '_') symname++;
            if (strcmp(symname, name) == 0) {
                if (out_slide) *out_slide = (uintptr_t)slide;
                if (out_header) *out_header = hdr;
                return (void *)((uintptr_t)base + (uintptr_t)slide + nl[k].n_value);
            }
        }
    }
    return NULL;
}

void *snow_resolve_symbol(const char *name)
{
    void *addr = dlsym(RTLD_DEFAULT, name);
    if (addr) return addr;
    addr = snow_image_header_for_symbol(name, NULL, NULL);
    if (addr) return addr;

#if SNOW_HAS_PINNED_SYMBOLS
    /* Pinned offsets are relative to the __TEXT vmaddr of image 0. */
    if (_dyld_image_count() > 0) {
        const struct mach_header_64 *hdr = NULL;
        uintptr_t slide = 0;
        snow_image_header_for_symbol("il2cpp_domain_get", &slide, &hdr);
        const struct mach_header_64 *main_hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
        if (main_hdr) {
            uintptr_t image_base = (uintptr_t)main_hdr;
            uint64_t text_vm = 0;
            const uint8_t *cmd = (const uint8_t *)main_hdr + sizeof(struct mach_header_64);
            for (uint32_t j = 0; j < main_hdr->ncmds; j++) {
                const struct load_command *lc = (const struct load_command *)cmd;
                if (lc->cmd == LC_SEGMENT_64 && strcmp(((const struct segment_command_64 *)lc)->segname, "__TEXT") == 0) {
                    text_vm = ((const struct segment_command_64 *)lc)->vmaddr;
                    break;
                }
                cmd += lc->cmdsize;
            }
            (void)hdr;
            (void)slide;
            {
#define SNOW_PIN(name, sym) \
                if (strcmp(name, "il2cpp_" #sym) == 0 && SNOW_IL2CPP_OFF_##sym) \
                    return (void *)(image_base + (SNOW_IL2CPP_OFF_##sym - text_vm));
                SNOW_PIN(name, domain_get)
                SNOW_PIN(name, domain_get_assemblies)
                SNOW_PIN(name, assembly_get_image)
                SNOW_PIN(name, image_get_class_count)
                SNOW_PIN(name, image_get_class)
                SNOW_PIN(name, class_get_name)
                SNOW_PIN(name, class_get_namespace)
                SNOW_PIN(name, class_get_methods)
                SNOW_PIN(name, method_get_name)
                SNOW_PIN(name, method_get_param_count)
                SNOW_PIN(name, class_get_fields)
                SNOW_PIN(name, field_get_name)
                SNOW_PIN(name, field_get_type)
                SNOW_PIN(name, type_get_name)
                SNOW_PIN(name, field_is_static)
                SNOW_PIN(name, field_get_value)
                SNOW_PIN(name, field_set_value)
                SNOW_PIN(name, field_static_get_value)
                SNOW_PIN(name, field_static_set_value)
                SNOW_PIN(name, object_new)
                SNOW_PIN(name, object_get_class)
                SNOW_PIN(name, runtime_invoke)
                SNOW_PIN(name, string_new)
                SNOW_PIN(name, string_length)
                SNOW_PIN(name, string_chars)
                SNOW_PIN(name, array_length)
                SNOW_PIN(name, array_get_element)
                SNOW_PIN(name, class_get_type)
                SNOW_PIN(name, type_get_object)
#undef SNOW_PIN
            }
        }
    }
#endif
    return NULL;
}

bool snow_il2cpp_resolve(void)
{
    SNOW_API_ENTRY(domain_get);
    SNOW_API_ENTRY(domain_get_assemblies);
    SNOW_API_ENTRY(assembly_get_image);
    SNOW_API_ENTRY(image_get_class_count);
    SNOW_API_ENTRY(image_get_class);
    SNOW_API_ENTRY(class_get_name);
    SNOW_API_ENTRY(class_get_namespace);
    SNOW_API_ENTRY(class_get_methods);
    SNOW_API_ENTRY(method_get_name);
    SNOW_API_ENTRY(method_get_param_count);
    SNOW_API_ENTRY(class_get_fields);
    SNOW_API_ENTRY(field_get_name);
    SNOW_API_ENTRY(field_get_type);
    SNOW_API_ENTRY(type_get_name);
    SNOW_API_ENTRY(field_is_static);
    SNOW_API_ENTRY(field_get_value);
    SNOW_API_ENTRY(field_set_value);
    SNOW_API_ENTRY(field_static_get_value);
    SNOW_API_ENTRY(field_static_set_value);
    SNOW_API_ENTRY(object_new);
    SNOW_API_ENTRY(object_get_class);
    SNOW_API_ENTRY(runtime_invoke);
    SNOW_API_ENTRY(string_new);
    SNOW_API_ENTRY(string_length);
    SNOW_API_ENTRY(string_chars);
    SNOW_API_ENTRY(array_length);
    SNOW_API_ENTRY(array_get_element);
    SNOW_API_ENTRY(class_get_type);
    SNOW_API_ENTRY(type_get_object);
    snow_api.il2cpp_free = (void (*)(void *))snow_resolve_symbol("il2cpp_free");
    if (!snow_api.il2cpp_free) snow_api.il2cpp_free = free;

    const Il2CppDomain *domain = snow_api.domain_get();
    if (!domain) return false;
    s_resolved = true;
    return true;
}

bool snow_il2cpp_ready(void)
{
    return s_resolved && snow_api.domain_get() != NULL;
}

void snow_lower_ascii(char *s)
{
    for (; s && *s; s++) {
        if (*s >= 'A' && *s <= 'Z') *s = (char)(*s + ('a' - 'A'));
    }
}

static bool contains_ci(const char *haystack, const char *needle);

static bool class_hint_matches(const Il2CppClass *klass, const char *hint, const char *ns_hint)
{
    const char *cname = snow_api.class_get_name(klass);
    const char *ns = snow_api.class_get_namespace(klass);
    if (!cname) return false;
    if (hint) {
        const char *dot = strrchr(hint, '.');
        if (dot) {
            size_t nslen = (size_t)(dot - hint);
            const char *cpart = dot + 1;
            if (!ns || strlen(ns) < nslen) return false;
            for (size_t i = 0; i < nslen; i++) {
                char a = ns[i], b = hint[i];
                if (a >= 'A' && a <= 'Z') a = (char)(a + ('a' - 'A'));
                if (b >= 'A' && b <= 'Z') b = (char)(b + ('a' - 'A'));
                if (a != b) return false;
            }
            if (!contains_ci(cname, cpart)) return false;
        } else if (!contains_ci(cname, hint)) {
            return false;
        }
    }
    if (ns_hint && (!ns || !contains_ci(ns, ns_hint))) return false;
    return true;
}

static bool name_matches_ci(const char *candidate, const char *wanted)
{
    if (!candidate || !wanted) return false;
    size_t n = strlen(wanted);
    if (strlen(candidate) != n) return false;
    for (size_t i = 0; i < n; i++) {
        char a = candidate[i], b = wanted[i];
        if (a >= 'A' && a <= 'Z') a = (char)(a + ('a' - 'A'));
        if (b >= 'A' && b <= 'Z') b = (char)(b + ('a' - 'A'));
        if (a != b) return false;
    }
    return true;
}

static bool contains_ci(const char *haystack, const char *needle)
{
    if (!haystack || !needle || !*needle) return true;
    size_t n = strlen(needle);
    for (const char *p = haystack; *p; p++) {
        size_t i = 0;
        for (; i < n; i++) {
            char a = p[i], b = needle[i];
            if (!a) break;
            if (a >= 'A' && a <= 'Z') a = (char)(a + ('a' - 'A'));
            if (b >= 'A' && b <= 'Z') b = (char)(b + ('a' - 'A'));
            if (a != b) break;
        }
        if (i == n) return true;
    }
    return false;
}

void snow_il2cpp_each_class(snow_class_visitor visitor, void *ctx)
{
    if (!s_resolved || !visitor) return;
    const Il2CppDomain *domain = snow_api.domain_get();
    if (!domain) return;
    size_t assembly_count = 0;
    const Il2CppAssembly **assemblies = snow_api.domain_get_assemblies(domain, &assembly_count);
    if (!assemblies) return;
    for (size_t i = 0; i < assembly_count; i++) {
        const Il2CppImage *image = snow_api.assembly_get_image(assemblies[i]);
        if (!image) continue;
        size_t class_count = snow_api.image_get_class_count(image);
        for (size_t j = 0; j < class_count; j++) {
            const Il2CppClass *klass = snow_api.image_get_class(image, j);
            if (!klass) continue;
            if (!visitor(klass, ctx)) return;
        }
    }
}

typedef struct {
    snow_instance_visitor visitor;
    void *ctx;
} instance_ctx;

static bool find_unity_object_class(const Il2CppClass *c, void *out)
{
    const char *name = snow_api.class_get_name(c);
    const char *ns = snow_api.class_get_namespace(c);
    if (name && ns && strcmp(name, "Object") == 0 && strcmp(ns, "UnityEngine") == 0) {
        *(const Il2CppClass **)out = c;
        return false;
    }
    return true;
}

static bool collect_instances_visitor(const Il2CppClass *klass, void *raw)
{
    instance_ctx *ic = (instance_ctx *)raw;
    (void)klass;

    MethodInfo *m = snow_il2cpp_find_method("UnityEngine.Resources", NULL,
                                            "FindObjectsOfTypeAll", 1);
    MethodInfo *om = snow_il2cpp_find_method("UnityEngine.Object", NULL,
                                             "FindObjectsOfType", 1);
    MethodInfo *use = m ? m : om;
    if (!use) return false;

    const Il2CppClass *obj_class = NULL;
    snow_il2cpp_each_class(find_unity_object_class, &obj_class);
    if (!obj_class) return false;

    Il2CppObject *type_obj = snow_api.type_get_object(snow_api.class_get_type(obj_class));
    if (!type_obj) return false;
    void *params[1] = { type_obj };
    Il2CppObject *exc = NULL;
    Il2CppObject *result = snow_api.runtime_invoke(use, NULL, params, &exc);
    if (!result) return false;

    Il2CppArray *arr = (Il2CppArray *)result;
    il2cpp_array_size_t len = snow_api.array_length(arr);
    for (il2cpp_array_size_t i = 0; i < len; i++) {
        Il2CppObject *obj = (Il2CppObject *)snow_api.array_get_element(arr, i);
        if (!obj) continue;
        const Il2CppClass *ck = snow_api.object_get_class(obj);
        if (ck) ic->visitor(obj, ck, ic->ctx);
    }
    return false;
}

void snow_il2cpp_each_unity_instance(snow_instance_visitor visitor, void *ctx)
{
    if (!s_resolved || !visitor) return;
    instance_ctx ic = { visitor, ctx };
    collect_instances_visitor(NULL, &ic);
}

typedef struct {
    const char *class_hint;
    const char *ns_hint;
    const char *method_name;
    int param_count;
    MethodInfo *found;
} method_search;

static bool find_method_visitor(const Il2CppClass *klass, void *raw)
{
    method_search *s = (method_search *)raw;
    if (!class_hint_matches(klass, s->class_hint, s->ns_hint)) return true;

    void *iter = NULL;
    const MethodInfo *m;
    while ((m = snow_api.class_get_methods(klass, &iter)) != NULL) {
        if (!name_matches_ci(snow_api.method_get_name(m), s->method_name)) continue;
        if (s->param_count >= 0 &&
            (int)snow_api.method_get_param_count(m) != s->param_count) continue;
        s->found = (MethodInfo *)m;
        return false;
    }
    return true;
}

MethodInfo *snow_il2cpp_find_method(const char *class_hint, const char *ns_hint,
                                    const char *method_name, int param_count)
{
    if (!s_resolved || !method_name) return NULL;
    method_search s = { class_hint, ns_hint, method_name, param_count, NULL };
    snow_il2cpp_each_class(find_method_visitor, &s);
    return s.found;
}

typedef struct {
    const char *class_hint;
    const char *field_name;
    FieldInfo *found;
} field_search;

static bool find_field_visitor(const Il2CppClass *klass, void *raw)
{
    field_search *s = (field_search *)raw;
    if (!class_hint_matches(klass, s->class_hint, NULL)) return true;
    void *iter = NULL;
    const FieldInfo *f;
    while ((f = snow_api.class_get_fields(klass, &iter)) != NULL) {
        if (name_matches_ci(snow_api.field_get_name(f), s->field_name)) {
            s->found = (FieldInfo *)f;
            return false;
        }
    }
    return true;
}

FieldInfo *snow_il2cpp_find_field(const char *class_hint, const char *field_name)
{
    if (!s_resolved || !field_name) return NULL;
    field_search s = { class_hint, field_name, NULL };
    snow_il2cpp_each_class(find_field_visitor, &s);
    return s.found;
}

Il2CppMethodPointer snow_il2cpp_hook_method(const char *class_hint, const char *method_name,
                                            int param_count, void *replacement)
{
    MethodInfo *m = snow_il2cpp_find_method(class_hint, NULL, method_name, param_count);
    if (!m || !replacement) return NULL;
    Il2CppMethodPointer orig = m->methodPointer;
    if (!orig) return NULL;
    m->methodPointer = (Il2CppMethodPointer)replacement;
    return orig;
}

typedef struct {
    const char *class_hint;
    const char *method_name;
    int param_count;
    void *replacement;
    Il2CppMethodPointer *originals;
    size_t max_originals;
    size_t count;
} hook_search;

static bool hook_all_visitor(const Il2CppClass *klass, void *raw)
{
    hook_search *s = (hook_search *)raw;
    if (!class_hint_matches(klass, s->class_hint, NULL)) return true;
    void *iter = NULL;
    const MethodInfo *m;
    while ((m = snow_api.class_get_methods(klass, &iter)) != NULL) {
        if (!name_matches_ci(snow_api.method_get_name(m), s->method_name)) continue;
        if (s->param_count >= 0 &&
            (int)snow_api.method_get_param_count(m) != s->param_count) continue;
        if (!m->methodPointer) continue;
        bool seen = false;
        for (size_t i = 0; i < s->count; i++) {
            if (s->originals[i] == m->methodPointer) { seen = true; break; }
        }
        if (!seen && s->count < s->max_originals) {
            s->originals[s->count++] = m->methodPointer;
        }
        ((MethodInfo *)m)->methodPointer = (Il2CppMethodPointer)s->replacement;
    }
    return true;
}

size_t snow_il2cpp_hook_all_named(const char *class_hint, const char *method_name,
                                  int param_count, void *replacement,
                                  Il2CppMethodPointer **out_originals, size_t max_originals)
{
    if (!s_resolved || !method_name || !replacement) return 0;
    Il2CppMethodPointer *buf = (Il2CppMethodPointer *)calloc(max_originals ? max_originals : 1,
                                                             sizeof(Il2CppMethodPointer));
    if (!buf) return 0;
    hook_search s = { class_hint, method_name, param_count, replacement,
                      buf, max_originals, 0 };
    snow_il2cpp_each_class(hook_all_visitor, &s);
    if (out_originals) *out_originals = buf;
    else free(buf);
    return s.count;
}

size_t snow_il2cpp_sweep_pointer(void *from, void *to)
{
    if (!from || !to || from == to) return 0;
    mach_vm_address_t addr = 0x10000;
    mach_vm_size_t size = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t info_count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object_name = MACH_PORT_NULL;
    size_t replaced = 0;

    while (mach_vm_region(mach_task_self(), &addr, &size, VM_REGION_BASIC_INFO_64,
                          (vm_region_info_t)&info, &info_count, &object_name) == KERN_SUCCESS) {
        uintptr_t end = (uintptr_t)addr + (uintptr_t)size;
        if ((info.protection & VM_PROT_WRITE) && (info.protection & VM_PROT_READ) &&
            !(info.protection & VM_PROT_EXECUTE) && size <= (16 * 1024 * 1024)) {
            const size_t chunk = 1024 * 1024;
            for (uintptr_t off = (uintptr_t)addr; off + 8 <= end && replaced < 512; off += chunk) {
                mach_vm_size_t want = (off + chunk <= end) ? chunk : (end - off);
                uint8_t *buf = (uint8_t *)malloc((size_t)want);
                if (!buf) break;
                mach_vm_size_t out_size = 0;
                if (mach_vm_read_overwrite(mach_task_self(), off, want,
                                           (mach_vm_address_t)buf, &out_size) == KERN_SUCCESS) {
                    for (size_t k = 0; k + sizeof(uintptr_t) <= out_size; k += sizeof(uintptr_t)) {
                        uintptr_t val;
                        memcpy(&val, buf + k, sizeof(val));
                        if (val == (uintptr_t)from) {
                            if (mach_vm_write(mach_task_self(), off + k,
                                              (vm_offset_t)to, sizeof(uintptr_t)) == KERN_SUCCESS) {
                                replaced++;
                            }
                        }
                    }
                }
                free(buf);
            }
        }
        if (end <= (uintptr_t)addr) break;
        addr = end;
        info_count = VM_REGION_BASIC_INFO_COUNT_64;
    }
    return replaced;
}

char *snow_utf8_from_il2cpp(const Il2CppString *str)
{
    if (!str) return NULL;
    int32_t len = snow_api.string_length(str);
    const uint16_t *chars = snow_api.string_chars(str);
    if (len < 0 || !chars) return NULL;
    char *out = (char *)malloc((size_t)len * 4 + 1);
    if (!out) return NULL;
    size_t o = 0;
    for (int32_t i = 0; i < len; i++) {
        uint32_t cp = chars[i];
        if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < len &&
            chars[i + 1] >= 0xDC00 && chars[i + 1] <= 0xDFFF) {
            cp = 0x10000 + ((cp - 0xD800) << 10) + (chars[++i] - 0xDC00);
        }
        if (cp < 0x80) out[o++] = (char)cp;
        else if (cp < 0x800) {
            out[o++] = (char)(0xC0 | (cp >> 6));
            out[o++] = (char)(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            out[o++] = (char)(0xE0 | (cp >> 12));
            out[o++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            out[o++] = (char)(0x80 | (cp & 0x3F));
        } else {
            out[o++] = (char)(0xF0 | (cp >> 18));
            out[o++] = (char)(0x80 | ((cp >> 12) & 0x3F));
            out[o++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            out[o++] = (char)(0x80 | (cp & 0x3F));
        }
    }
    out[o] = '\0';
    return out;
}

Il2CppString *snow_il2cpp_string(const char *utf8)
{
    return utf8 ? snow_api.string_new(utf8) : NULL;
}
