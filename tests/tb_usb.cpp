// SPDX-License-Identifier: EUPL-1.2
// Clavier et manette USB, des fils jusqu'à la matrice du Squale. Les touches attendues viennent de la table de Phosquale.
#include "Vusb_input.h"
#include "usbmodel.h"
#include "verilated.h"
#include <cstdio>
extern "C" {
#include "squale.h"
}
extern "C" const uint8_t open_rom[0x2000] = {};
static VerilatedContext ctx;
static Vusb_input top{&ctx};
static UsbKeyboard dev;
static int bad, pulses[7];
static void run(double ms)
{
    static int acc;
    for (long n = (long)(ms * 27000); n--;) {
        top.clk = 0; top.eval(); top.clk = 1; top.eval();
        pulses[0] += top.menu_toggle; pulses[1] += top.menu_up; pulses[2] += top.menu_down; pulses[3] += top.menu_ok; pulses[4] += top.menu_esc; pulses[5] += top.menu_left; pulses[6] += top.menu_right;
        if ((acc += 12) >= 27) {
            acc -= 27;
            bool en = top.usb_dp__en;
            dev.clock(en, top.usb_dp__out, top.usb_dm__out);
            top.usb_dp = en ? top.usb_dp__out : dev.dp;
            top.usb_dm = en ? top.usb_dm__out : dev.dm;
            top.usb_clk = 0; top.eval(); top.usb_clk = 1; top.eval();
        }
    }
}
static void check(bool ok, const char *what) { if (!ok) { bad++; printf("ÉCHEC : %s\n", what); } }
static void expect(uint64_t keys, int mods, int joy, const char *what)
{
    if (top.keys != keys || top.mods != mods || top.joy != joy) { bad++; printf("ÉCHEC %s : %016lX %d %02X, attendu %016lX %d %02X\n", what, (long)top.keys, top.mods, top.joy, (long)keys, mods, joy); }
}
int main()
{
    dev.plugged = false;
    top.usb_dp = top.usb_dm = 0;
    top.rst = 1; run(0.1); top.rst = 0;
    run(50);
    check(!top.present, "rien de branché");
    dev.plugged = true;
    run(700);
    check(top.present && dev.configured, "clavier reconnu");
    // AZERTY : code HID et caractère que Phosquale rattache à la touche
    static const struct { int code; char c; } t[] = {
        {0x14, 'a'}, {0x05, 'b'}, {0x06, 'c'}, {0x07, 'd'}, {0x08, 'e'}, {0x09, 'f'}, {0x0A, 'g'}, {0x0B, 'h'}, {0x0C, 'i'}, {0x0D, 'j'}, {0x0E, 'k'},
        {0x0F, 'l'}, {0x33, 'm'}, {0x11, 'n'}, {0x12, 'o'}, {0x13, 'p'}, {0x04, 'q'}, {0x15, 'r'}, {0x16, 's'}, {0x17, 't'}, {0x18, 'u'}, {0x19, 'v'},
        {0x1D, 'w'}, {0x1B, 'x'}, {0x1C, 'y'}, {0x1A, 'z'}, {0x1E, '1'}, {0x1F, '2'}, {0x20, '3'}, {0x21, '4'}, {0x22, '5'}, {0x23, '6'}, {0x24, '7'},
        {0x25, '8'}, {0x26, '9'}, {0x27, '0'}, {0x2C, ' '}, {0x28, '\r'}, {0x2A, '\b'}, {0x10, ','}, {0x36, ';'}, {0x37, ':'}, {0x38, '/'}, {0x2D, '-'},
        {0x64, '.'}, {0x29, '\033'}};
    for (auto &k : t) {
        int r, b; bool s;
        if (!key_lookup(k.c, &r, &b, &s) || s) { check(false, "table de Phosquale"); continue; }
        dev.press(0, {k.code}); run(25);
        expect(1ull << (8 * r + b), 0, 0, std::string("touche ").append(1, k.c).c_str());
    }
    dev.press(0x02, {0x14, 0x1E, 0x52}); run(25);
    expect(1ull << 9 | 1ull << 25 | 1ull << 7, 2, 0, "Shift, A, 1 et haut ensemble");
    dev.press(0x10, {0x39}); run(25);
    expect(0, 5, 0, "Ctrl droit et Verr. Maj.");
    dev.press(0, {0x60, 0x5E, 0x62}); run(25);
    expect(0, 0, 0x89, "manette au pavé numérique");
    dev.press(0, {0x14}); run(25);
    dev.press(0, {1, 1, 1, 1, 1, 1}); run(25);
    expect(1ull << 9, 0, 0, "trop de touches : rapport ignoré");
    dev.press(0, {0x3E}); run(25); check(top.restart, "F5");
    dev.press(0, {}); run(25); check(!top.restart, "F5 relâchée"); expect(0, 0, 0, "tout relâché");
    // menu
    for (int &p : pulses) p = 0;
    dev.press(0, {0x3A}); run(25); dev.press(0, {0x51}); run(25);
    check(pulses[0] == 1 && !pulses[2], "F1 ouvre, flèche sans effet menu fermé");
    top.menu_open = 1; dev.press(0, {}); run(25);
    dev.press(0, {0x51}); run(25); dev.press(0, {0x52}); run(25); dev.press(0, {0x50}); run(25); dev.press(0, {0x4F}); run(25); dev.press(0, {0x28}); run(25);
    expect(0, 0, 0, "menu ouvert : rien pour la machine");
    check(pulses[1] == 1 && pulses[2] == 1 && pulses[3] == 1 && !pulses[4] && pulses[5] == 1 && pulses[6] == 1, "flèches et Entrée dans le menu");
    top.menu_open = 0; run(5);
    expect(0, 0, 0, "Entrée encore tenue à la fermeture");
    dev.press(0, {}); run(25); dev.press(0, {0x28}); run(25);
    expect(1ull << 23, 0, 0, "Entrée après relâchement");
    // débranché touche tenue, puis manette à la place
    dev.plugged = false; run(300);
    check(!top.present, "débranché"); expect(0, 0, 0, "touches lâchées au débranchement");
    dev = UsbKeyboard(); dev.subclass = 0; dev.proto = 0; run(700);
    check(top.present, "manette reconnue");
    dev.raw({1, 0x7F, 0x7F, 0x7F, 0xFF, 0x2F, 0, 0}); run(25); expect(0, 0, 0x84, "manette : bas et tir");
    dev.raw({1, 0x7F, 0x7F, 0x00, 0x7F, 0x0F, 0, 0}); run(25); expect(0, 0, 0x02, "manette : gauche");
    dev.raw({1, 0x7F, 0x7F, 0x7F, 0x7F, 0x0F, 0, 0}); run(25); expect(0, 0, 0, "manette au repos");
    if (!dev.error.empty()) check(false, dev.error.c_str());
    printf("USB : %d touches ; manette : %ld rapports, %ld NAK, %ld réinitialisations : %s\n", (int)(sizeof t / sizeof *t), dev.sent, dev.naks, dev.resets, bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
