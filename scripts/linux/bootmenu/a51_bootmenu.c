// SPDX-License-Identifier: MIT
// Xiaomi Book S 12.4 (a51) ARM64 UEFI Touch Graphical Dual-Boot Menu
// Supports UEFI GOP (auto-rotated landscape on 1600x2560 panel),
// Touchscreen (EFI_ABSOLUTE_POINTER_PROTOCOL), Keyboard/Volume keys,
// direct launch of GooglebookOS Android 17 (EL2), Windows 11, and GRUB fallback.

#include <efi.h>
#include <efilib.h>

#ifndef EFI_ABSOLUTE_POINTER_PROTOCOL_GUID
#define EFI_ABSOLUTE_POINTER_PROTOCOL_GUID \
	{ 0x8D59D32B, 0xC655, 0x4AE9, { 0x9B, 0x15, 0xF2, 0x59, 0x04, 0x99, 0x2A, 0x43 } }
#endif

typedef struct {
	UINT64 AbsoluteMinX;
	UINT64 AbsoluteMinY;
	UINT64 AbsoluteMinZ;
	UINT64 AbsoluteMaxX;
	UINT64 AbsoluteMaxY;
	UINT64 AbsoluteMaxZ;
	UINT32 Attributes;
} A51_ABS_PTR_MODE;

typedef struct {
	UINT64 CurrentX;
	UINT64 CurrentY;
	UINT64 CurrentZ;
	UINT32 ActiveButtons;
} A51_ABS_PTR_STATE;

typedef struct _A51_ABS_PTR_PROTO {
	EFI_STATUS (EFIAPI *Reset)(struct _A51_ABS_PTR_PROTO *This, BOOLEAN ExtendedVerification);
	EFI_STATUS (EFIAPI *GetState)(struct _A51_ABS_PTR_PROTO *This, A51_ABS_PTR_STATE *State);
	EFI_EVENT WaitForInput;
	A51_ABS_PTR_MODE *Mode;
} A51_ABS_PTR_PROTO;

/* Minimal 8x8 uppercase/lowercase/digit/punctuation bitmap font (ASCII 32..122) */
static const UINT8 font8x8[96][8] = {
	[' ' - 32] = {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00},
	['!' - 32] = {0x18,0x3C,0x3C,0x18,0x18,0x00,0x18,0x00},
	['(' - 32] = {0x0C,0x18,0x30,0x30,0x30,0x18,0x0C,0x00},
	[')' - 32] = {0x30,0x18,0x0C,0x0C,0x0C,0x18,0x30,0x00},
	['+' - 32] = {0x00,0x18,0x18,0x7E,0x18,0x18,0x00,0x00},
	[',' - 32] = {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x30},
	['-' - 32] = {0x00,0x00,0x00,0x7E,0x00,0x00,0x00,0x00},
	['.' - 32] = {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00},
	['/' - 32] = {0x06,0x0C,0x18,0x30,0x60,0x40,0x00,0x00},
	['0' - 32] = {0x3C,0x66,0x6E,0x76,0x66,0x66,0x3C,0x00},
	['1' - 32] = {0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00},
	['2' - 32] = {0x3C,0x66,0x06,0x1C,0x30,0x60,0x7E,0x00},
	['3' - 32] = {0x3C,0x66,0x06,0x1C,0x06,0x66,0x3C,0x00},
	['4' - 32] = {0x0C,0x1C,0x3C,0x6C,0x7E,0x0C,0x0C,0x00},
	['5' - 32] = {0x7E,0x60,0x7C,0x06,0x06,0x66,0x3C,0x00},
	['6' - 32] = {0x3C,0x60,0x7C,0x66,0x66,0x66,0x3C,0x00},
	['7' - 32] = {0x7E,0x66,0x0C,0x18,0x18,0x18,0x18,0x00},
	['8' - 32] = {0x3C,0x66,0x66,0x3C,0x66,0x66,0x3C,0x00},
	['9' - 32] = {0x3C,0x66,0x66,0x3E,0x06,0x0C,0x38,0x00},
	[':' - 32] = {0x00,0x18,0x18,0x00,0x18,0x18,0x00,0x00},
	['A' - 32] = {0x18,0x3C,0x66,0x66,0x7E,0x66,0x66,0x00},
	['B' - 32] = {0x7C,0x66,0x66,0x7C,0x66,0x66,0x7C,0x00},
	['C' - 32] = {0x3C,0x66,0x60,0x60,0x60,0x66,0x3C,0x00},
	['D' - 32] = {0x78,0x6C,0x66,0x66,0x66,0x6C,0x78,0x00},
	['E' - 32] = {0x7E,0x60,0x60,0x78,0x60,0x60,0x7E,0x00},
	['F' - 32] = {0x7E,0x60,0x60,0x78,0x60,0x60,0x60,0x00},
	['G' - 32] = {0x3C,0x66,0x60,0x6E,0x66,0x66,0x3E,0x00},
	['H' - 32] = {0x66,0x66,0x66,0x7E,0x66,0x66,0x66,0x00},
	['I' - 32] = {0x3C,0x18,0x18,0x18,0x18,0x18,0x3C,0x00},
	['J' - 32] = {0x1E,0x0C,0x0C,0x0C,0x6C,0x6C,0x38,0x00},
	['K' - 32] = {0x66,0x6C,0x78,0x70,0x78,0x6C,0x66,0x00},
	['L' - 32] = {0x60,0x60,0x60,0x60,0x60,0x60,0x7E,0x00},
	['M' - 32] = {0x63,0x77,0x7F,0x6B,0x63,0x63,0x63,0x00},
	['N' - 32] = {0x66,0x76,0x7E,0x7E,0x6E,0x66,0x66,0x00},
	['O' - 32] = {0x3C,0x66,0x66,0x66,0x66,0x66,0x3C,0x00},
	['P' - 32] = {0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00},
	['Q' - 32] = {0x3C,0x66,0x66,0x66,0x6A,0x6C,0x36,0x00},
	['R' - 32] = {0x7C,0x66,0x66,0x7C,0x6C,0x66,0x66,0x00},
	['S' - 32] = {0x3C,0x66,0x60,0x3C,0x06,0x66,0x3C,0x00},
	['T' - 32] = {0x7E,0x18,0x18,0x18,0x18,0x18,0x18,0x00},
	['U' - 32] = {0x66,0x66,0x66,0x66,0x66,0x66,0x3C,0x00},
	['V' - 32] = {0x66,0x66,0x66,0x66,0x66,0x3C,0x18,0x00},
	['W' - 32] = {0x63,0x63,0x63,0x6B,0x7F,0x77,0x63,0x00},
	['X' - 32] = {0x66,0x66,0x3C,0x18,0x3C,0x66,0x66,0x00},
	['Y' - 32] = {0x66,0x66,0x66,0x3C,0x18,0x18,0x18,0x00},
	['Z' - 32] = {0x7E,0x06,0x0C,0x18,0x30,0x60,0x7E,0x00},
	['a' - 32] = {0x00,0x00,0x3C,0x06,0x3E,0x66,0x3E,0x00},
	['b' - 32] = {0x60,0x60,0x7C,0x66,0x66,0x66,0x7C,0x00},
	['c' - 32] = {0x00,0x00,0x3C,0x60,0x60,0x60,0x3C,0x00},
	['d' - 32] = {0x06,0x06,0x3E,0x66,0x66,0x66,0x3E,0x00},
	['e' - 32] = {0x00,0x00,0x3C,0x66,0x7E,0x60,0x3C,0x00},
	['f' - 32] = {0x1C,0x30,0x7C,0x30,0x30,0x30,0x30,0x00},
	['g' - 32] = {0x00,0x00,0x3E,0x66,0x66,0x3E,0x06,0x3C},
	['h' - 32] = {0x60,0x60,0x7C,0x66,0x66,0x66,0x66,0x00},
	['i' - 32] = {0x18,0x00,0x38,0x18,0x18,0x18,0x3C,0x00},
	['j' - 32] = {0x0C,0x00,0x1C,0x0C,0x0C,0x0C,0x6C,0x38},
	['k' - 32] = {0x60,0x60,0x66,0x6C,0x78,0x6C,0x66,0x00},
	['l' - 32] = {0x38,0x18,0x18,0x18,0x18,0x18,0x3C,0x00},
	['m' - 32] = {0x00,0x00,0x76,0x7F,0x6B,0x6B,0x63,0x00},
	['n' - 32] = {0x00,0x00,0x7C,0x66,0x66,0x66,0x66,0x00},
	['o' - 32] = {0x00,0x00,0x3C,0x66,0x66,0x66,0x3C,0x00},
	['p' - 32] = {0x00,0x00,0x7C,0x66,0x66,0x7C,0x60,0x60},
	['q' - 32] = {0x00,0x00,0x3E,0x66,0x66,0x3E,0x06,0x06},
	['r' - 32] = {0x00,0x00,0x7C,0x66,0x60,0x60,0x60,0x00},
	['s' - 32] = {0x00,0x00,0x3E,0x60,0x3C,0x06,0x7C,0x00},
	['t' - 32] = {0x30,0x30,0x7C,0x30,0x30,0x30,0x1C,0x00},
	['u' - 32] = {0x00,0x00,0x66,0x66,0x66,0x66,0x3E,0x00},
	['v' - 32] = {0x00,0x00,0x66,0x66,0x66,0x3C,0x18,0x00},
	['w' - 32] = {0x00,0x00,0x63,0x6B,0x6B,0x7F,0x36,0x00},
	['x' - 32] = {0x00,0x00,0x66,0x3C,0x18,0x3C,0x66,0x00},
	['y' - 32] = {0x00,0x00,0x66,0x66,0x66,0x3E,0x06,0x3C},
	['z' - 32] = {0x00,0x00,0x7E,0x0C,0x18,0x30,0x7E,0x00},
};

typedef struct {
	UINT32 *fb;
	UINT32 phys_w, phys_h, stride;
	UINT32 lw, lh;
	BOOLEAN rot90;
	BOOLEAN rgb;
} Canvas;

typedef struct {
	INT32 x, y, w, h;
} Rect;

static inline UINT32 pack_color(const Canvas *c, UINT32 rgb)
{
	if (c->rgb) {
		UINT32 r = (rgb >> 16) & 0xFF;
		UINT32 g = (rgb >> 8) & 0xFF;
		UINT32 b = rgb & 0xFF;
		return (b << 16) | (g << 8) | r;
	}
	return rgb;
}

static inline void put_px(const Canvas *c, INT32 lx, INT32 ly, UINT32 col)
{
	UINT32 px, py;
	if (lx < 0 || ly < 0 || (UINT32)lx >= c->lw || (UINT32)ly >= c->lh)
		return;
	if (c->rot90) {
		px = c->phys_w - 1 - (UINT32)ly;
		py = (UINT32)lx;
	} else {
		px = (UINT32)lx;
		py = (UINT32)ly;
	}
	c->fb[py * c->stride + px] = col;
}

static void fill_rect(const Canvas *c, INT32 x, INT32 y, INT32 w, INT32 h, UINT32 rgb)
{
	UINT32 col = pack_color(c, rgb);
	for (INT32 j = y; j < y + h; j++)
		for (INT32 i = x; i < x + w; i++)
			put_px(c, i, j, col);
}

static void stroke_rect(const Canvas *c, INT32 x, INT32 y, INT32 w, INT32 h, INT32 t, UINT32 rgb)
{
	fill_rect(c, x, y, w, t, rgb);
	fill_rect(c, x, y + h - t, w, t, rgb);
	fill_rect(c, x, y, t, h, rgb);
	fill_rect(c, x + w - t, y, t, h, rgb);
}

static void draw_char(const Canvas *c, INT32 x, INT32 y, char ch, INT32 scale, UINT32 rgb)
{
	if (ch < 32 || ch > 122)
		ch = ' ';
	const UINT8 *glyph = font8x8[(UINT8)ch - 32];
	UINT32 col = pack_color(c, rgb);
	for (INT32 row = 0; row < 8; row++) {
		UINT8 bits = glyph[row];
		for (INT32 bit = 0; bit < 8; bit++) {
			if (bits & (0x80 >> bit)) {
				for (INT32 sy = 0; sy < scale; sy++)
					for (INT32 sx = 0; sx < scale; sx++)
						put_px(c, x + bit * scale + sx, y + row * scale + sy, col);
			}
		}
	}
}

static INT32 str_len_ascii(const char *s)
{
	INT32 n = 0;
	while (s[n]) n++;
	return n;
}

static void draw_text_centered(const Canvas *c, INT32 cx, INT32 y, const char *s, INT32 scale, UINT32 rgb)
{
	INT32 len = str_len_ascii(s);
	INT32 total_w = len * 8 * scale;
	INT32 x = cx - total_w / 2;
	for (INT32 i = 0; i < len; i++)
		draw_char(c, x + i * 8 * scale, y, s[i], scale, rgb);
}

static void draw_android_icon(const Canvas *c, INT32 cx, INT32 cy, INT32 s, UINT32 rgb)
{
	/* Stylized Android head + antennae + eyes */
	INT32 r = s;
	UINT32 col = pack_color(c, rgb);
	UINT32 eye = pack_color(c, 0x161B22);
	/* Semicircle dome */
	for (INT32 dy = -r; dy <= 0; dy++) {
		for (INT32 dx = -r; dx <= r; dx++) {
			if (dx * dx + dy * dy <= r * r)
				put_px(c, cx + dx, cy + dy + r / 3, col);
		}
	}
	/* Lower body bar */
	fill_rect(c, cx - r, cy + r / 3 + 4, r * 2, r / 3, rgb);
	/* Antennae */
	for (INT32 i = 0; i < r / 2; i++) {
		fill_rect(c, cx - r / 2 - i / 2, cy - r + r / 3 - i + 6, 8, 8, rgb);
		fill_rect(c, cx + r / 2 + i / 2 - 8, cy - r + r / 3 - i + 6, 8, 8, rgb);
	}
	/* Eyes */
	INT32 er = r / 8;
	for (INT32 dy = -er; dy <= er; dy++) {
		for (INT32 dx = -er; dx <= er; dx++) {
			if (dx * dx + dy * dy <= er * er) {
				put_px(c, cx - r / 3 + dx, cy - r / 8 + dy, eye);
				put_px(c, cx + r / 3 + dx, cy - r / 8 + dy, eye);
			}
		}
	}
}

static void draw_windows_icon(const Canvas *c, INT32 cx, INT32 cy, INT32 s, UINT32 rgb)
{
	INT32 gap = s / 10;
	INT32 tile = (s * 2 - gap) / 2;
	INT32 x0 = cx - s;
	INT32 y0 = cy - s + s / 4;
	fill_rect(c, x0, y0, tile, tile, rgb);
	fill_rect(c, x0 + tile + gap, y0, tile, tile, rgb);
	fill_rect(c, x0, y0 + tile + gap, tile, tile, rgb);
	fill_rect(c, x0 + tile + gap, y0 + tile + gap, tile, tile, rgb);
}

static BOOLEAN pt_in_rect(INT32 x, INT32 y, Rect r)
{
	return (x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h);
}

static void read_bootmenu_cfg(EFI_HANDLE image, INT32 *def_sel, INT32 *timeout_sec)
{
	EFI_LOADED_IMAGE *loaded = NULL;
	EFI_GUID li_guid = EFI_LOADED_IMAGE_PROTOCOL_GUID;
	EFI_GUID fs_guid = EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID;
	EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs = NULL;
	EFI_FILE_HANDLE root = NULL, f = NULL;
	char buf[256];
	UINTN sz = sizeof(buf) - 1;

	if (EFI_ERROR(uefi_call_wrapper(BS->HandleProtocol, 3, image, &li_guid, (void **)&loaded)) || !loaded)
		return;
	if (EFI_ERROR(uefi_call_wrapper(BS->HandleProtocol, 3, loaded->DeviceHandle, &fs_guid, (void **)&fs)) || !fs)
		return;
	if (EFI_ERROR(uefi_call_wrapper(fs->OpenVolume, 2, fs, &root)) || !root)
		return;
	if (EFI_ERROR(uefi_call_wrapper(root->Open, 5, root, &f, L"\\A51\\bootmenu.cfg", EFI_FILE_MODE_READ, 0)) || !f) {
		uefi_call_wrapper(root->Close, 1, root);
		return;
	}
	if (!EFI_ERROR(uefi_call_wrapper(f->Read, 3, f, &sz, buf))) {
		buf[sz] = '\0';
		for (UINTN i = 0; i < sz; i++) {
			if (i + 15 <= sz && CompareMem(&buf[i], "default=windows", 15) == 0)
				*def_sel = 1;
			if (i + 15 <= sz && CompareMem(&buf[i], "default=android", 15) == 0)
				*def_sel = 0;
			if (i + 8 < sz && CompareMem(&buf[i], "timeout=", 8) == 0) {
				INT32 v = 0;
				UINTN j = i + 8;
				while (j < sz && buf[j] >= '0' && buf[j] <= '9') {
					v = v * 10 + (buf[j] - '0');
					j++;
				}
				if (v >= 0 && v <= 60)
					*timeout_sec = v;
			}
		}
	}
	uefi_call_wrapper(f->Close, 1, f);
	uefi_call_wrapper(root->Close, 1, root);
}

static EFI_STATUS launch_on_handle(EFI_HANDLE parent, EFI_HANDLE dev_handle, CHAR16 *rel_path)
{
	EFI_DEVICE_PATH *dp = FileDevicePath(dev_handle, rel_path);
	EFI_HANDLE child = NULL;
	EFI_STATUS st;

	if (!dp)
		return EFI_OUT_OF_RESOURCES;
	st = uefi_call_wrapper(BS->LoadImage, 6, FALSE, parent, dp, NULL, 0, &child);
	FreePool(dp);
	if (EFI_ERROR(st))
		return st;
	return uefi_call_wrapper(BS->StartImage, 3, child, NULL, NULL);
}

static EFI_STATUS launch_windows(EFI_HANDLE parent)
{
	EFI_GUID fs_guid = EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID;
	EFI_HANDLE *handles = NULL;
	UINTN count = 0;
	EFI_STATUS st;

	st = uefi_call_wrapper(BS->LocateHandleBuffer, 5, ByProtocol, &fs_guid, NULL, &count, &handles);
	if (EFI_ERROR(st) || !handles)
		return st;

	st = EFI_NOT_FOUND;
	for (UINTN i = 0; i < count; i++) {
		EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs = NULL;
		EFI_FILE_HANDLE root = NULL, f = NULL;
		if (EFI_ERROR(uefi_call_wrapper(BS->HandleProtocol, 3, handles[i], &fs_guid, (void **)&fs)))
			continue;
		if (EFI_ERROR(uefi_call_wrapper(fs->OpenVolume, 2, fs, &root)))
			continue;
		if (!EFI_ERROR(uefi_call_wrapper(root->Open, 5, root, &f, L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi", EFI_FILE_MODE_READ, 0))) {
			uefi_call_wrapper(f->Close, 1, f);
			uefi_call_wrapper(root->Close, 1, root);
			st = launch_on_handle(parent, handles[i], L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi");
			if (!EFI_ERROR(st))
				break;
		} else {
			uefi_call_wrapper(root->Close, 1, root);
		}
	}
	FreePool(handles);
	return st;
}

static void connect_all_controllers(void)
{
	EFI_HANDLE *handles = NULL;
	UINTN count = 0;

	if (!EFI_ERROR(uefi_call_wrapper(BS->LocateHandleBuffer, 5, AllHandles, NULL, NULL, &count, &handles)) && handles) {
		for (UINTN i = 0; i < count; i++)
			uefi_call_wrapper(BS->ConnectController, 4, handles[i], NULL, NULL, TRUE);
		FreePool(handles);
	}
}

static void draw_debug_touch(const Canvas *c, UINTN nptrs, UINT64 rx, UINT64 ry, UINT32 btn, INT32 lx, INT32 ly)
{
	char buf[80];
	INT32 pos = 0;
	const char *p = "Touch H=";
	while (*p) buf[pos++] = *p++;
	buf[pos++] = (char)('0' + (nptrs % 10));
	p = " raw=";
	while (*p) buf[pos++] = *p++;
	/* print up to 5 digits of rx */
	UINT64 v = rx; char tmp[16]; INT32 tn = 0;
	do { tmp[tn++] = (char)('0' + (v % 10)); v /= 10; } while (v && tn < 12);
	while (tn > 0) buf[pos++] = tmp[--tn];
	buf[pos++] = ',';
	v = ry; tn = 0;
	do { tmp[tn++] = (char)('0' + (v % 10)); v /= 10; } while (v && tn < 12);
	while (tn > 0) buf[pos++] = tmp[--tn];
	p = " btn=";
	while (*p) buf[pos++] = *p++;
	buf[pos++] = (char)('0' + (btn & 7));
	p = " xy=";
	while (*p) buf[pos++] = *p++;
	if (lx < 0) { buf[pos++] = '-'; lx = -lx; }
	v = (UINT64)lx; tn = 0;
	do { tmp[tn++] = (char)('0' + (v % 10)); v /= 10; } while (v && tn < 12);
	while (tn > 0) buf[pos++] = tmp[--tn];
	buf[pos++] = ',';
	if (ly < 0) { buf[pos++] = '-'; ly = -ly; }
	v = (UINT64)ly; tn = 0;
	do { tmp[tn++] = (char)('0' + (v % 10)); v /= 10; } while (v && tn < 12);
	while (tn > 0) buf[pos++] = tmp[--tn];
	buf[pos] = '\0';

	fill_rect(c, 20, (INT32)c->lh - 34, 960, 26, 0x0D1117);
	for (INT32 i = 0; i < pos; i++)
		draw_char(c, 24 + i * 16, (INT32)c->lh - 30, buf[i], 2, 0x484F58);
}

static void render_countdown(const Canvas *c, INT32 sel, INT32 countdown)
{
	UINT32 bg = 0x0D1117;
	UINT32 muted = 0x8B949E;
	UINT32 amber = 0xF59E0B;
	INT32 s_sub = (c->lw >= 2000) ? 3 : 2;
	INT32 fy = (INT32)c->lh - (INT32)c->lh / 11;

	fill_rect(c, 0, fy - 6, (INT32)c->lw, 8 * s_sub + 16, bg);
	if (countdown > 0) {
		char msg[64];
		const char *target = (sel == 1) ? "Windows 11" : "Android 17";
		INT32 pos = 0;
		const char *p1 = "Auto-booting ";
		const char *p2 = " in ";
		while (*p1) msg[pos++] = *p1++;
		while (*target) msg[pos++] = *target++;
		while (*p2) msg[pos++] = *p2++;
		if (countdown >= 10) msg[pos++] = (char)('0' + (countdown / 10));
		msg[pos++] = (char)('0' + (countdown % 10));
		msg[pos++] = 's';
		msg[pos++] = '.';
		msg[pos++] = '.';
		msg[pos++] = '.';
		msg[pos] = '\0';
		draw_text_centered(c, (INT32)c->lw / 2, fy, msg, s_sub, amber);
	} else {
		draw_text_centered(c, (INT32)c->lw / 2, fy, "Tap selected card again (or press Enter) to boot", s_sub, muted);
	}
}

static void render_ui(const Canvas *c, Rect cards[5], INT32 sel, INT32 countdown, BOOLEAN touch_ok)
{
	UINT32 bg = 0x0D1117;
	UINT32 card_bg = 0x161B22;
	UINT32 card_sel_bg = 0x1E2631;
	UINT32 border_idle = 0x30363D;
	UINT32 fg = 0xF0F6FC;
	UINT32 muted = 0x8B949E;
	UINT32 green = 0x3DDC84;
	UINT32 blue = 0x38BDF8;
	UINT32 amber = 0xF59E0B;

	fill_rect(c, 0, 0, (INT32)c->lw, (INT32)c->lh, bg);

	/* Header */
	INT32 s_title = (c->lw >= 2000) ? 6 : 4;
	INT32 s_sub   = (c->lw >= 2000) ? 3 : 2;
	draw_text_centered(c, (INT32)c->lw / 2, (INT32)c->lh / 11, "Xiaomi Book S 12.4", s_title, fg);
	draw_text_centered(c, (INT32)c->lw / 2, (INT32)c->lh / 11 + 8 * s_title + 20,
			   touch_ok ? "Tap an OS to select, tap again to boot (or Arrow + Enter)" : "Use Arrow / Volume keys + Enter",
			   s_sub, muted);

	/* Two main OS cards */
	for (INT32 idx = 0; idx < 2; idx++) {
		Rect r = cards[idx];
		BOOLEAN active = (sel == idx);
		UINT32 accent = (idx == 0) ? green : blue;
		fill_rect(c, r.x, r.y, r.w, r.h, active ? card_sel_bg : card_bg);
		stroke_rect(c, r.x, r.y, r.w, r.h, active ? 8 : 3, active ? accent : border_idle);
		fill_rect(c, r.x, r.y, r.w, 12, accent);

		INT32 icx = r.x + r.w / 2;
		INT32 icy = r.y + r.h * 38 / 100;
		INT32 isz = r.h / 5;
		if (idx == 0) {
			draw_android_icon(c, icx, icy, isz, green);
			draw_text_centered(c, icx, r.y + r.h * 66 / 100, "Android 17", s_title - 1, fg);
			draw_text_centered(c, icx, r.y + r.h * 80 / 100, "GooglebookOS (EL2 + Venus)", s_sub, muted);
		} else {
			draw_windows_icon(c, icx, icy, isz, blue);
			draw_text_centered(c, icx, r.y + r.h * 66 / 100, "Windows 11", s_title - 1, fg);
			draw_text_centered(c, icx, r.y + r.h * 80 / 100, "Windows Boot Manager", s_sub, muted);
		}
	}

	/* Bottom 3 action pills: GRUB / Reboot / Power Off */
	const char *labels[3] = { "GRUB / EL1", "Reboot", "Power Off" };
	for (INT32 i = 0; i < 3; i++) {
		Rect r = cards[2 + i];
		BOOLEAN active = (sel == 2 + i);
		fill_rect(c, r.x, r.y, r.w, r.h, active ? card_sel_bg : card_bg);
		stroke_rect(c, r.x, r.y, r.w, r.h, active ? 6 : 2, active ? amber : border_idle);
		draw_text_centered(c, r.x + r.w / 2, r.y + (r.h - 8 * s_sub) / 2, labels[i], s_sub,
				   active ? fg : muted);
	}

	render_countdown(c, sel, countdown);
}

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image, EFI_SYSTEM_TABLE *st)
{
	EFI_GUID gop_guid = EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID;
	EFI_GUID li_guid  = EFI_LOADED_IMAGE_PROTOCOL_GUID;
	EFI_GUID abs_guid = EFI_ABSOLUTE_POINTER_PROTOCOL_GUID;
	EFI_GRAPHICS_OUTPUT_PROTOCOL *gop = NULL;
	EFI_LOADED_IMAGE *loaded = NULL;
	A51_ABS_PTR_PROTO **ptrs = NULL;
	UINTN ptr_count = 0;
	Canvas c;
	Rect cards[5];
	INT32 sel = 0;
	INT32 timeout_sec = 5;
	BOOLEAN touch_ok = FALSE;
	UINT64 last_raw_x = 0, last_raw_y = 0;
	BOOLEAN have_raw = FALSE;

	InitializeLib(image, st);
	uefi_call_wrapper(BS->SetWatchdogTimer, 4, 0, 0, 0, NULL);
	/* Force UEFI to connect I2C-HID touchscreen & input DXE drivers (skipped by Fast Boot) */
	connect_all_controllers();

	read_bootmenu_cfg(image, &sel, &timeout_sec);
	uefi_call_wrapper(BS->HandleProtocol, 3, image, &li_guid, (void **)&loaded);

	if (EFI_ERROR(uefi_call_wrapper(BS->LocateProtocol, 3, &gop_guid, NULL, (void **)&gop)) || !gop) {
		/* No GOP: fall back immediately to GRUB */
		if (loaded)
			launch_on_handle(image, loaded->DeviceHandle, L"\\EFI\\BOOT\\GRUBAA64.EFI");
		return EFI_UNSUPPORTED;
	}

	c.fb = (UINT32 *)(UINTN)gop->Mode->FrameBufferBase;
	c.phys_w = gop->Mode->Info->HorizontalResolution;
	c.phys_h = gop->Mode->Info->VerticalResolution;
	c.stride = gop->Mode->Info->PixelsPerScanLine;
	c.rgb = (gop->Mode->Info->PixelFormat == PixelRedGreenBlueReserved8BitPerColor);
	/* Book S panel is physically 1600x2560 portrait; rotate 90 deg CCW to 2560x1600 landscape */
	c.rot90 = (c.phys_h > c.phys_w);
	c.lw = c.rot90 ? c.phys_h : c.phys_w;
	c.lh = c.rot90 ? c.phys_w : c.phys_h;

	/* Locate all UEFI touchscreen (Absolute Pointer) handles */
	{
		EFI_HANDLE *handles = NULL;
		UINTN nh = 0;
		if (!EFI_ERROR(uefi_call_wrapper(BS->LocateHandleBuffer, 5, ByProtocol, &abs_guid, NULL, &nh, &handles)) && nh > 0) {
			ptrs = AllocateZeroPool(nh * sizeof(A51_ABS_PTR_PROTO *));
			if (ptrs) {
				for (UINTN i = 0; i < nh; i++) {
					A51_ABS_PTR_PROTO *p = NULL;
					if (!EFI_ERROR(uefi_call_wrapper(BS->HandleProtocol, 3, handles[i], &abs_guid, (void **)&p)) && p && p->Mode) {
						if (p->Mode->AbsoluteMaxX > p->Mode->AbsoluteMinX &&
						    p->Mode->AbsoluteMaxY > p->Mode->AbsoluteMinY) {
							uefi_call_wrapper(p->Reset, 2, p, FALSE);
							ptrs[ptr_count++] = p;
							touch_ok = TRUE;
						}
					}
				}
			}
			FreePool(handles);
		}
	}

	/* Compute responsive layout rectangles */
	{
		INT32 margin_x = (INT32)c.lw / 10;
		INT32 gap_x    = (INT32)c.lw / 20;
		INT32 card_w   = ((INT32)c.lw - 2 * margin_x - gap_x) / 2;
		INT32 card_y   = (INT32)c.lh * 24 / 100;
		INT32 card_h   = (INT32)c.lh * 46 / 100;
		cards[0] = (Rect){ margin_x, card_y, card_w, card_h };
		cards[1] = (Rect){ margin_x + card_w + gap_x, card_y, card_w, card_h };

		INT32 pill_y = (INT32)c.lh * 76 / 100;
		INT32 pill_h = (INT32)c.lh * 9 / 100;
		INT32 pill_gap = (INT32)c.lw / 32;
		INT32 pill_w = ((INT32)c.lw - 2 * margin_x - 2 * pill_gap) / 3;
		for (INT32 i = 0; i < 3; i++)
			cards[2 + i] = (Rect){ margin_x + i * (pill_w + pill_gap), pill_y, pill_w, pill_h };
	}

	/* Clear any stale keystrokes */
	uefi_call_wrapper(ST->ConIn->Reset, 2, ST->ConIn, FALSE);

	INT32 ticks = 0;
	BOOLEAN counting = (timeout_sec > 0);
	render_ui(&c, cards, sel, counting ? timeout_sec : 0, touch_ok);
	draw_debug_touch(&c, ptr_count, 0, 0, 0, 0, 0);

	/* Drain any stale boot-time pointer state */
	for (UINTN i = 0; i < ptr_count; i++) {
		A51_ABS_PTR_STATE s;
		while (!EFI_ERROR(uefi_call_wrapper(ptrs[i]->GetState, 2, ptrs[i], &s))) {
			last_raw_x = s.CurrentX;
			last_raw_y = s.CurrentY;
		}
	}

	for (;;) {
		INT32 action = -1;
		BOOLEAN redraw = FALSE;

		/* 1. Poll keyboard / volume buttons */
		EFI_INPUT_KEY key;
		if (!EFI_ERROR(uefi_call_wrapper(ST->ConIn->ReadKeyStroke, 2, ST->ConIn, &key))) {
			counting = FALSE;
			redraw = TRUE;
			if (key.ScanCode == SCAN_LEFT || key.ScanCode == SCAN_UP) {
				sel = (sel + 4) % 5;
			} else if (key.ScanCode == SCAN_RIGHT || key.ScanCode == SCAN_DOWN) {
				sel = (sel + 1) % 5;
			} else if (key.UnicodeChar == CHAR_CARRIAGE_RETURN || key.UnicodeChar == L' ') {
				action = sel;
			} else if (key.UnicodeChar == L'1') {
				action = 0;
			} else if (key.UnicodeChar == L'2') {
				action = 1;
			} else if (key.UnicodeChar == L'g' || key.UnicodeChar == L'G' || key.ScanCode == SCAN_ESC) {
				action = 2;
			}
		}

		/* 2. Poll touchscreen (Absolute Pointer) */
		for (UINTN i = 0; i < ptr_count; i++) {
			A51_ABS_PTR_STATE s;
			while (!EFI_ERROR(uefi_call_wrapper(ptrs[i]->GetState, 2, ptrs[i], &s))) {
				BOOLEAN pressed = (s.ActiveButtons != 0) || (s.CurrentZ > 0);
				BOOLEAN moved = (s.CurrentX != last_raw_x || s.CurrentY != last_raw_y);
				if (!pressed && !moved) {
					have_raw = FALSE;
					continue;
				}
				UINT64 rx = ptrs[i]->Mode->AbsoluteMaxX - ptrs[i]->Mode->AbsoluteMinX;
				UINT64 ry = ptrs[i]->Mode->AbsoluteMaxY - ptrs[i]->Mode->AbsoluteMinY;
				UINT64 nx = (s.CurrentX > ptrs[i]->Mode->AbsoluteMinX) ? (s.CurrentX - ptrs[i]->Mode->AbsoluteMinX) : 0;
				UINT64 ny = (s.CurrentY > ptrs[i]->Mode->AbsoluteMinY) ? (s.CurrentY - ptrs[i]->Mode->AbsoluteMinY) : 0;
				INT32 lx, ly;
				if (c.rot90) {
					lx = (INT32)((ny * c.lw) / ry);
					ly = (INT32)(c.lh - 1 - ((nx * c.lh) / rx));
				} else {
					lx = (INT32)((nx * c.lw) / rx);
					ly = (INT32)((ny * c.lh) / ry);
				}
				draw_debug_touch(&c, ptr_count, s.CurrentX, s.CurrentY, s.ActiveButtons, lx, ly);
				fill_rect(&c, lx - 10, ly - 10, 20, 20, 0xF59E0B);

				/* Debounce held finger: only trigger card action on fresh touch-down */
				if (have_raw && pressed)
					continue;
				last_raw_x = s.CurrentX;
				last_raw_y = s.CurrentY;
				have_raw = pressed;
				if (!pressed && (s.CurrentX == 0 && s.CurrentY == 0))
					continue;

				counting = FALSE;
				for (INT32 k = 0; k < 5; k++) {
					if (pt_in_rect(lx, ly, cards[k])) {
						if (sel == k) {
							action = k;
						} else {
							sel = k;
							redraw = TRUE;
						}
						break;
					}
				}
				if (action >= 0)
					break;
			}
			if (action >= 0)
				break;
		}

		/* 3. Countdown timer (50 ms tick) — update ONLY the footer strip (zero flicker) */
		if (counting && action < 0) {
			ticks++;
			if (ticks >= 20) {
				ticks = 0;
				timeout_sec--;
				if (timeout_sec <= 0)
					action = sel;
				else
					render_countdown(&c, sel, timeout_sec);
			}
		}

		if (action >= 0) {
			if (action == 0 && loaded) {
				draw_text_centered(&c, (INT32)c.lw / 2, (INT32)c.lh - (INT32)c.lh / 11,
						   "Booting Android 17 (EL2)...", 3, 0x3DDC84);
				launch_on_handle(image, loaded->DeviceHandle, L"\\A51\\a51-el2launch.efi");
			} else if (action == 1) {
				draw_text_centered(&c, (INT32)c.lw / 2, (INT32)c.lh - (INT32)c.lh / 11,
						   "Booting Windows 11...", 3, 0x38BDF8);
				launch_windows(image);
			} else if (action == 2 && loaded) {
				launch_on_handle(image, loaded->DeviceHandle, L"\\EFI\\BOOT\\GRUBAA64.EFI");
			} else if (action == 3) {
				uefi_call_wrapper(RT->ResetSystem, 4, EfiResetCold, EFI_SUCCESS, 0, NULL);
			} else if (action == 4) {
				uefi_call_wrapper(RT->ResetSystem, 4, EfiResetShutdown, EFI_SUCCESS, 0, NULL);
			}
			/* If launch returned, cancel countdown and redraw */
			counting = FALSE;
			redraw = TRUE;
		}

		if (redraw)
			render_ui(&c, cards, sel, counting ? timeout_sec : 0, touch_ok);

		uefi_call_wrapper(BS->Stall, 1, 50000); /* 50 ms */
	}
}
