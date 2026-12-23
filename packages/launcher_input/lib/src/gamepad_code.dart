/// Well-known EV_KEY codes for Xbox, PlayStation and Switch pads on Linux.
class GamepadCode {
  static const int btnSouth = 0x130; // A / Croix / B (Nintendo)
  static const int btnEast = 0x131; // B / Rond / A (Nintendo)
  static const int btnNorth = 0x133; // Y / Triangle / X (Nintendo)
  static const int btnWest = 0x134; // X / Carré / Y (Nintendo)
  static const int btnTl = 0x136; // LB / L1 / L
  static const int btnTr = 0x137; // RB / R1 / R
  static const int btnTl2 = 0x138; // LT / L2 / ZL
  static const int btnTr2 = 0x139; // RT / R2 / ZR
  static const int btnSelect = 0x13a; // View / Share / "-" / Select
  static const int btnStart = 0x13b; // Menu / Options / "+" / Start
  static const int btnMode = 0x13c; // Guide / Xbox / PS / Home
  static const int btnThumbl = 0x13d; // L3 (Left stick click)
  static const int btnThumbr = 0x13e; // R3 (Right stick click)

  // D-pad émis sous forme de boutons (selon les drivers/firmwares)
  static const int btnDpadUp = 0x220;
  static const int btnDpadDown = 0x221;
  static const int btnDpadLeft = 0x222;
  static const int btnDpadRight = 0x223;

  const GamepadCode._();

  static const Map<int, String> names = {
    btnSouth: 'A / Cross',
    btnEast: 'B / Circle',
    btnNorth: 'Y / Triangle',
    btnWest: 'X / Square',
    btnTl: 'LB / L1',
    btnTr: 'RB / R1',
    btnTl2: 'LT / L2',
    btnTr2: 'RT / R2',
    btnSelect: 'View / Minus / Select',
    btnStart: 'Menu / Plus / Start',
    btnMode: 'Guide / Home',
    btnThumbl: 'L3',
    btnThumbr: 'R3',
    btnDpadUp: 'DPad-Up',
    btnDpadDown: 'DPad-Down',
    btnDpadLeft: 'DPad-Left',
    btnDpadRight: 'DPad-Right',
  };

  /// Libellé lisible pour les logs et l'UI, avec repli hexadécimal.
  static String label(int code) => names[code] ?? '0x${code.toRadixString(16)}';
}
