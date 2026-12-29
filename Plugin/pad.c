// VIceMac's plugin for the game's process. VIceMac reads a Switch 2 Pro Controller itself and writes it into
// vicemac-pad.bin beside this plugin; here XInputGetState answers slot 0 with it. Every other slot, and slot 0 while
// VIceMac's controller is away, goes to the real XInput. The game's rumble goes back the same way.
// Built by Plugin/build.sh. No C library, so it stays a few kilobytes.
#include <windows.h>
#include <xinput.h>

// The same layout as PadFile in Sources/SwitchPad.swift.
struct shared {
    volatile DWORD magic, beat, connected;
    XINPUT_GAMEPAD pad;
    volatile DWORD rumble; // low motor in the lower half, high motor in the upper
};
#define MAGIC 0x31445056 // "VPD1"
_Static_assert(sizeof(struct shared) == 28, "layout");

typedef DWORD(WINAPI *get_fn)(DWORD, XINPUT_STATE *);
typedef DWORD(WINAPI *set_fn)(DWORD, XINPUT_VIBRATION *);
static struct shared *shared;
static get_fn real_get;
static set_fn real_set;

// A VIceMac that quit or hangs must not leave a stick held: its beat has to move at least once a second.
static BOOL live(void)
{
    static volatile DWORD last, since;
    DWORD now = GetTickCount(), beat = shared->beat;
    if (shared->magic != MAGIC || !shared->connected) return FALSE;
    if (beat != last) { last = beat; since = now; }
    return now - since < 1000;
}

static DWORD WINAPI get_state(DWORD slot, XINPUT_STATE *out)
{
    if (slot || !out || !live()) return real_get(slot, out);
    out->dwPacketNumber = shared->beat;
    out->Gamepad = shared->pad;
    return ERROR_SUCCESS;
}

static DWORD WINAPI set_state(DWORD slot, XINPUT_VIBRATION *v)
{
    if (slot || !v || !live()) return real_set(slot, v);
    shared->rumble = v->wLeftMotorSpeed | (DWORD)v->wRightMotorSpeed << 16;
    return ERROR_SUCCESS;
}

// The program finds XInput through its import table, so that is where the two calls are swapped.
static void *swap(const char *name, void *with)
{
    BYTE *base = (BYTE *)GetModuleHandleW(NULL);
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    DWORD at = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!at) return NULL;
    for (IMAGE_IMPORT_DESCRIPTOR *d = (IMAGE_IMPORT_DESCRIPTOR *)(base + at); d->Name; d++) {
        if (CompareStringA(LOCALE_INVARIANT, NORM_IGNORECASE, (char *)base + d->Name, 6, "xinput", 6) != CSTR_EQUAL || !d->OriginalFirstThunk) continue;
        IMAGE_THUNK_DATA *names = (IMAGE_THUNK_DATA *)(base + d->OriginalFirstThunk), *calls = (IMAGE_THUNK_DATA *)(base + d->FirstThunk);
        for (; names->u1.AddressOfData; names++, calls++) {
            if (IMAGE_SNAP_BY_ORDINAL(names->u1.Ordinal)) continue;
            if (lstrcmpA((char *)((IMAGE_IMPORT_BY_NAME *)(base + names->u1.AddressOfData))->Name, name)) continue;
            void *old = (void *)calls->u1.Function;
            DWORD was;
            if (!VirtualProtect(&calls->u1.Function, sizeof(void *), PAGE_READWRITE, &was)) return NULL;
            if (with) InterlockedExchangePointer((void **)&calls->u1.Function, with);
            VirtualProtect(&calls->u1.Function, sizeof(void *), was, &was);
            return old;
        }
    }
    return NULL;
}

BOOL WINAPI DllMain(HINSTANCE self, DWORD why, LPVOID reserved)
{
    static WCHAR path[1024];
    (void)reserved;
    if (why != DLL_PROCESS_ATTACH) return TRUE;
    DisableThreadLibraryCalls(self);
    DWORD n = GetModuleFileNameW(self, path, 1000);
    while (n && path[n - 1] != '\\') n--;
    lstrcpyW(path + n, L"vicemac-pad.bin");
    HANDLE file = CreateFileW(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    if (file == INVALID_HANDLE_VALUE || GetFileSize(file, NULL) < sizeof(struct shared)) return TRUE;
    HANDLE map = CreateFileMappingW(file, NULL, PAGE_READWRITE, 0, 0, NULL);
    shared = map ? MapViewOfFile(map, FILE_MAP_READ | FILE_MAP_WRITE, 0, 0, sizeof(struct shared)) : NULL;
    if (!shared) return TRUE;
    // Both real calls are known before either is replaced: the game may be asking already.
    real_get = (get_fn)swap("XInputGetState", NULL);
    real_set = (set_fn)swap("XInputSetState", NULL);
    if (real_get && real_set) { swap("XInputGetState", get_state); swap("XInputSetState", set_state); }
    return TRUE;
}
