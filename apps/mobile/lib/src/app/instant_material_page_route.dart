import 'package:flutter/material.dart';

/// A page route for sections that switch without a transition animation.
class InstantMaterialPageRoute<T> extends MaterialPageRoute<T> {
  InstantMaterialPageRoute({required super.builder, super.settings});

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;
}
