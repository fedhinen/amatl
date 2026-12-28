/// Colors from DESIGN.md (only the ones the app uses), and the text style they go with.
library;

import 'package:flutter/widgets.dart';

const sidebar = Color(0xFFEEEEF0);
const surface = Color(0xFFFFFFFF);
const hover = Color(0xFFF3F3F5);
const sidebarHover = Color(0xFFE3E3E7);
const tileNeutral = Color(0xFFF0F0F3);
const tableHeader = Color(0xFFF7F7F8);
const hairline = Color(0xFFE4E4E8);
const border = Color(0xFFD4D4DA);
const ink = Color(0xFF1C1C1F);
const secondary = Color(0xFF5F5F68);
const tertiary = Color(0xFF76767E);
const accent = Color(0xFF0B63D6);
const accentHover = Color(0xFF0A56BB);
const accentSoft = Color(0xFFE8F0FC);
const accentSelection = Color(0xFFCFE0FA);
const danger = Color(0xFFC4313A);
const dangerSoft = Color(0xFFFBEDEE);
const dangerEdge = Color(0xFFF0C9CC);

/// Colors for blocs, sections and strokes, which store the index: don't reorder. Only for the emblem and ink.
const tags = [
  ('Azul', Color(0xFF2563D9)),
  ('Índigo', Color(0xFF5B4FD6)),
  ('Violeta', Color(0xFF8B3FC4)),
  ('Frambuesa', Color(0xFFC23768)),
  ('Naranja', Color(0xFFC25414)),
  ('Ámbar', Color(0xFFA87405)),
  ('Verde', Color(0xFF1F8A55)),
  ('Grafito', Color(0xFF4F5560)),
];

const shadowLg = [
  BoxShadow(color: Color(0x1A000000), offset: Offset(0, 10), blurRadius: 15, spreadRadius: -3),
  BoxShadow(color: Color(0x1A000000), offset: Offset(0, 4), blurRadius: 6, spreadRadius: -4),
];

/// System-font style; [line] is the line height in pixels.
TextStyle text(double size, {double? line, FontWeight weight = FontWeight.w400, Color color = ink}) => TextStyle(
      fontFamily: '.AppleSystemUIFont',
      fontSize: size,
      height: line == null ? null : line / size,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: 0,
      fontWeight: weight,
      color: color,
    );
