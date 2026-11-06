import 'package:flutter/material.dart';

class MusicRoomLogo extends StatelessWidget {
  const MusicRoomLogo({this.size = 44, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/music_room_logo.png',
    width: size,
    height: size,
    semanticLabel: 'Music Room logo',
    filterQuality: FilterQuality.high,
  );
}
