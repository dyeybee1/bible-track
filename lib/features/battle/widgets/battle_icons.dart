import 'package:flutter/material.dart';

/// Pinned Google Material Symbols Outlined Unicode mappings; see asset manifest.
abstract final class BattleSymbols {
  static const close = IconData(0xe5cd, fontFamily: family);
  static const family = 'BattleSymbolsOutlined';
  static const addLink = IconData(0xe178, fontFamily: family);
  static const arrowBack = IconData(0xe5c4, fontFamily: family);
  static const arrowForward = IconData(0xe5c8, fontFamily: family);
  static const cancel = IconData(0xe888, fontFamily: family);
  static const check = IconData(0xe668, fontFamily: family);
  static const checkCircle = IconData(0xf0be, fontFamily: family);
  static const contentCopy = IconData(0xe14d, fontFamily: family);
  static const contentPaste = IconData(0xe14f, fontFamily: family);
  static const emojiEvents = IconData(0xea23, fontFamily: family);
  static const error = IconData(0xf8b6, fontFamily: family);
  static const eventBusy = IconData(0xe615, fontFamily: family);
  static const expandLess = IconData(0xe5ce, fontFamily: family);
  static const expandMore = IconData(0xe5cf, fontFamily: family);
  static const flag = IconData(0xf0c6, fontFamily: family);
  static const group = IconData(0xea21, fontFamily: family);
  static const groupAdd = IconData(0xe7f0, fontFamily: family);
  static const handshake = IconData(0xebcb, fontFamily: family);
  static const home = IconData(0xe9b2, fontFamily: family);
  static const hourglassTop = IconData(0xea5b, fontFamily: family);
  static const lock = IconData(0xe899, fontFamily: family);
  static const login = IconData(0xea77, fontFamily: family);
  static const menuBook = IconData(0xea19, fontFamily: family);
  static const militaryTech = IconData(0xea3f, fontFamily: family);
  static const person = IconData(0xf0d3, fontFamily: family);
  static const personOff = IconData(0xe510, fontFamily: family);
  static const personSearch = IconData(0xf106, fontFamily: family);
  static const quiz = IconData(0xf04c, fontFamily: family);
  static const radioButtonUnchecked = IconData(0xe836, fontFamily: family);
  static const refresh = IconData(0xe5d5, fontFamily: family);
  static const replay = IconData(0xe042, fontFamily: family);
  static const search = IconData(0xef7a, fontFamily: family);
  static const share = IconData(0xe80d, fontFamily: family);
  static const shuffle = IconData(0xe043, fontFamily: family);
  static const sportsEsports = IconData(0xea28, fontFamily: family);
  static const sync = IconData(0xe627, fontFamily: family);
  static const timer = IconData(0xe425, fontFamily: family);
  static const timerOff = IconData(0xe426, fontFamily: family);
  static const translate = IconData(0xe8e2, fontFamily: family);
  static const tune = IconData(0xe429, fontFamily: family);
  static const wifiFind = IconData(0xeb31, fontFamily: family);
  static const wifiOff = IconData(0xe648, fontFamily: family);
  static const workspacePremium = IconData(0xe7af, fontFamily: family);

  static const all = <String, IconData>{
    'close': close,
    'add_link': addLink,
    'arrow_back': arrowBack,
    'arrow_forward': arrowForward,
    'cancel': cancel,
    'check': check,
    'check_circle': checkCircle,
    'content_copy': contentCopy,
    'content_paste': contentPaste,
    'emoji_events': emojiEvents,
    'error': error,
    'event_busy': eventBusy,
    'expand_less': expandLess,
    'expand_more': expandMore,
    'flag': flag,
    'group': group,
    'group_add': groupAdd,
    'handshake': handshake,
    'home': home,
    'hourglass_top': hourglassTop,
    'lock': lock,
    'login': login,
    'menu_book': menuBook,
    'military_tech': militaryTech,
    'person': person,
    'person_off': personOff,
    'person_search': personSearch,
    'quiz': quiz,
    'radio_button_unchecked': radioButtonUnchecked,
    'refresh': refresh,
    'replay': replay,
    'search': search,
    'share': share,
    'shuffle': shuffle,
    'sports_esports': sportsEsports,
    'sync': sync,
    'timer': timer,
    'timer_off': timerOff,
    'translate': translate,
    'tune': tune,
    'wifi_find': wifiFind,
    'wifi_off': wifiOff,
    'workspace_premium': workspacePremium,
  };
}

class BattleIcon extends StatelessWidget {
  const BattleIcon(
    this.icon, {
    super.key,
    this.size = 22,
    this.color,
    this.filled = false,
    this.semanticLabel,
  });
  final IconData icon;
  final double size;
  final Color? color;
  final bool filled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: size,
    color: color,
    fill: filled ? 1 : 0,
    weight: 400,
    grade: 0,
    opticalSize: 24,
    semanticLabel: semanticLabel,
  );
}
