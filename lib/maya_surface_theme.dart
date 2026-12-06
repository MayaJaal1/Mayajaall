import 'package:flutter/material.dart';

class MayaSurfaceTheme {
  static ThemeData apply(
    ThemeData base, {
    required Color background,
    required Color surface,
    required Color border,
  }) {
    final accent = base.colorScheme.primary;
    return base.copyWith(
      scaffoldBackgroundColor: background,
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface,
        actionTextColor: accent,
        contentTextStyle: const TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        indicatorColor: accent.withOpacity(.15),
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

String mayaTelegramThemeScript(Color accent) {
  final hex = '#${(accent.value & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  return '''(()=>{
    if(location.origin!=='https://web.telegram.org')return;
    let style=document.getElementById('maya-theme');
    if(!style){style=document.createElement('style');style.id='maya-theme';document.head.appendChild(style);}
    style.textContent=`:root,body,.theme-dark,.night{
      color-scheme:dark!important;--body-background-color:#070a08!important;
      --surface-color:#0e1511!important;--primary-color:$hex!important;
      --primary-text-color:#f3f7f4!important;--secondary-text-color:#9aafa0!important;
      --border-color:#1b281f!important;--color-background:#0e1511!important;
      --color-background-secondary:#070a08!important;--color-primary:$hex!important;
      --color-text:#f3f7f4!important;--color-borders:#1b281f!important;
    }body{background:#070a08!important}`;
  })();''';
}
