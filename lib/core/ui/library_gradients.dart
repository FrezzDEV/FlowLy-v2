import 'package:flutter/material.dart';

import '../theme/flowly_ui.dart';

LinearGradient get favoritesGradient => _diagonal(FlowLyUi.style.value.favorites);

LinearGradient get downloadsGradient => _diagonal(FlowLyUi.style.value.downloads);

LinearGradient _diagonal(List<Color> colors) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors,
    );
