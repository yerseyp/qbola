/// Tokens de diseño de Qbolá 1.0.
///
/// Son la fuente de verdad de espaciado, radios, tamaños y tiempos de
/// animación. Ninguna pantalla ni componente debe usar números mágicos:
/// todo se referencia desde aquí. Ver `docs/qbola-1-0-ui-ux.md`.
library;

import 'package:flutter/animation.dart';

/// Escala de espaciado (múltiplos de 4, con base 8).
abstract final class QbolaSpacing {
  /// 2 px — separación mínima (p. ej. entre label y valor).
  static const double hair = 2;

  /// 4 px.
  static const double xs = 4;

  /// 8 px.
  static const double sm = 8;

  /// 12 px.
  static const double md = 12;

  /// 16 px — margen lateral estándar de pantalla.
  static const double lg = 16;

  /// 20 px.
  static const double xl = 20;

  /// 24 px.
  static const double xxl = 24;

  /// 32 px.
  static const double xxxl = 32;

  /// 40 px.
  static const double huge = 40;

  /// Margen lateral estándar del contenido.
  static const double screen = lg;

  /// Separación vertical entre secciones.
  static const double section = xxl;

  /// Margen interno estándar de una tarjeta.
  static const double card = lg;
}

/// Radios de esquina.
abstract final class QbolaRadius {
  /// 8 px — elementos pequeños (chips, cuadros internos).
  static const double sm = 8;

  /// 12 px — controles (botones, campos, avatar cuadrado).
  static const double md = 12;

  /// 16 px — tarjetas y contenedores.
  static const double lg = 16;

  /// 20 px — bloques destacados y hojas.
  static const double xl = 20;

  /// 28 px — hojas inferiores y contenedores tipo "modal".
  static const double xxl = 28;

  /// Radio tipo píldora.
  static const double pill = 999;
}

/// Tamaños recurrentes de la interfaz.
abstract final class QbolaSizes {
  /// Área táctil mínima recomendada (accesibilidad).
  static const double touchTargetMin = 48;

  /// Altura de la barra superior.
  static const double appBarHeight = 56;

  /// Altura de la barra de navegación inferior.
  static const double bottomNavHeight = 64;

  /// Avatar pequeño (filas densas, chips).
  static const double avatarSm = 32;

  /// Avatar mediano (filas de lista, cabeceras).
  static const double avatarMd = 44;

  /// Avatar grande (cabecera de perfil de contacto).
  static const double avatarLg = 56;

  /// Avatar extra grande (perfil, "Yo").
  static const double avatarXl = 96;

  /// Icono pequeño (dentro de badges y metadatos).
  static const double iconSm = 18;

  /// Icono mediano (acción estándar).
  static const double iconMd = 22;

  /// Icono grande (cabeceras y estados vacíos).
  static const double iconLg = 28;

  /// Icono extra grande (ilustración de estado vacío).
  static const double iconXl = 44;

  /// Lado del código QR mostrado en pantalla.
  static const double qrSize = 220;

  /// Punto de presencia (en línea).
  static const double statusDot = 12;

  /// Grosor de separadores de un pelo.
  static const double hairline = 1;

  /// Ancho máximo de una burbuja de chat (fracción del ancho disponible).
  static const double bubbleMaxWidthFactor = 0.82;

  /// Ancho máximo del contenido en pantallas anchas (tablet/escritorio).
  static const double contentMaxWidth = 560;

  /// Altura mínima de botones principales.
  static const double buttonHeight = 52;
}

/// Métricas de la conversación (UI compacta).
///
/// Se mantienen separadas de [QbolaSpacing]/[QbolaSizes] para compactar solo
/// el chat sin alterar el resto de pantallas. Ver `docs/qbola-1-0-ui-ux.md`.
abstract final class QbolaChat {
  /// Radio de las esquinas "grandes" de una burbuja.
  static const double bubbleRadius = 18;

  /// Radio de la esquina "de cola" (la que da dirección).
  static const double bubbleTailRadius = 6;

  /// Padding horizontal interno de una burbuja.
  static const double bubblePaddingH = 12;

  /// Padding vertical interno de una burbuja (clave para ganar densidad).
  static const double bubblePaddingV = 6;

  /// Interlineado del texto de un mensaje (más ajustado que el del cuerpo).
  static const double bubbleTextHeight = 1.3;

  /// Separación horizontal entre el texto y su hora/checks.
  static const double bubbleMetaGap = 6;

  /// Separación entre mensajes consecutivos del **mismo** remitente.
  static const double spacingSameSender = 3;

  /// Separación entre mensajes de remitentes **distintos**.
  static const double spacingOtherSender = 10;

  /// Margen lateral de la lista de mensajes.
  static const double listPaddingH = 12;

  /// Margen vertical (inferior) de la lista de mensajes.
  static const double listPaddingV = 8;

  /// Alto del panel de emojis del compositor.
  static const double emojiPanelHeight = 208;

  /// Lado del botón circular de micrófono/enviar.
  static const double composerActionSize = 44;
}

/// Duraciones de animación. Deliberadamente cortas: Qbolá se siente
/// inmediata, no decorativa.
abstract final class QbolaDurations {
  /// 120 ms — microinteracciones (ripple, cambio de estado).
  static const Duration fast = Duration(milliseconds: 120);

  /// 200 ms — transición estándar (aparición, cambio de pantalla).
  static const Duration normal = Duration(milliseconds: 200);

  /// 320 ms — transiciones de mayor recorrido (hojas, overlays).
  static const Duration slow = Duration(milliseconds: 320);
}

/// Curvas de animación.
///
/// No se usan curvas con rebote (`bounce`/`elastic`): envejecen mal y
/// chocan con la sensación de seriedad que busca Qbolá.
abstract final class QbolaCurves {
  /// Curva estándar para casi todo.
  static const Curve standard = Curves.easeOutCubic;

  /// Curva para entradas destacadas (cabeceras, overlays).
  static const Curve emphasized = Curves.easeOutQuart;
}
