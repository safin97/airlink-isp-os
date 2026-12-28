import 'package:flutter/material.dart';

/// Launcher colours shared by app cards, headers and the project background.
extension WorkspaceColors on BuildContext {
  bool get workspaceNight => Theme.of(this).brightness == Brightness.dark;
  Color get workspaceInk =>
      workspaceNight ? const Color(0xfff1f5f9) : const Color(0xff18243b);
  Color get workspaceMuted =>
      workspaceNight ? const Color(0xffb8c5dc) : const Color(0xff52627a);
  Color get workspaceAccent =>
      workspaceNight ? const Color(0xffffd275) : const Color(0xff79520a);
  Color get workspaceSurface =>
      workspaceNight ? const Color(0xff1b2942) : Colors.white;
  Color get workspaceBorder =>
      workspaceNight ? const Color(0xff34435c) : const Color(0xffccd7e5);
  Color get workspaceHeader =>
      workspaceNight ? const Color(0xff111e34) : const Color(0xfff7faff);
  List<Color> get workspaceBackground => workspaceNight
      ? const [Color(0xff0b1528), Color(0xff192a4a), Color(0xff25233f)]
      : const [Color(0xfff7faff), Color(0xffeaf2ff), Color(0xfff5efff)];
  List<Color> get workspaceFeatured => workspaceNight
      ? const [Color(0xff3b3a31), Color(0xff202c41)]
      : const [Color(0xfffff1c8), Color(0xfffffcf3)];
}
