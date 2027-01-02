import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';
import 'package:airlink_isp_os/app_language.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:airlink_isp_os/kss_design.dart';
import 'package:airlink_isp_os/kss_home.dart';

final class LogoFile extends PlatformFile {
  @override
  String get name => 'logo.png';
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class LogoPicker extends FilePickerPlatform {
  bool cancel = false;
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['png', 'jpg', 'jpeg', 'webp']);
    return cancel ? [] : [LogoFile()];
  }
}

void main() {
  const original = '/api/zos/airlink/assets/original';
  const replacement = '/api/zos/airlink/assets/replacement';
  const cover = '/api/zos/airlink/assets/cover';
  late LogoPicker picker;

  setUp(() {
    final previous = FilePickerPlatform.instance;
    picker = LogoPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);
    appLanguage.value = AppLanguage.english;
    addTearDown(() => appLanguage.value = AppLanguage.english);
  });

  ZosClient client(Future<http.Response> Function(http.Request) send) =>
      ZosClient(
        storageKey: 'logo-test',
        store: MemoryStore(),
        client: MockClient(send),
      );

  Future<void> editor(
    WidgetTester tester, {
    required ZosClient api,
    required Future<void> Function(Map<String, dynamic>) save,
    bool section = false,
    String image = original,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: appLanguage.value.rtl
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: KssAppEditor(
            client: api,
            section: section,
            managerEditing: !section,
            app: {
              'id': section ? 'section-shop' : 'shop',
              'name': {'en': 'Shop', 'ku': '', 'ckb': '', 'ar': ''},
              'mode': section ? 'section' : 'soon',
              'icon_image': image,
              'cover_image': cover,
            },
            // Keep the editor open so both the saved payload and preview can be checked.
            saveApp: (value) async {
              await save(value);
              throw ZosError('Changed', 409);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final section in [true, false]) {
    for (final width in [320.0, 1280.0]) {
      testWidgets(
        '${section ? 'section' : 'app'} logo upload and removal at $width',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          if (width == 320) appLanguage.value = AppLanguage.arabic;
          Map<String, dynamic>? saved;
          var uploads = 0;
          await editor(
            tester,
            section: section,
            api: client((r) async {
              expect(r.method, 'POST');
              expect(r.url.path, '/api/zos/kss/apps/assets');
              expect(
                r.headers['content-type'],
                startsWith('multipart/form-data;'),
              );
              expect(r.bodyBytes, isNotEmpty);
              uploads++;
              return http.Response(jsonEncode({'image': replacement}), 201);
            }),
            save: (v) async => saved = v,
          );
          final upload = find.byKey(const ValueKey('kss-app-upload-logo'));
          expect(upload.hitTestable(), findsOneWidget);
          await tester.tap(upload);
          await tester.pumpAndSettle();
          expect(uploads, 1);
          final preview = find.byKey(const ValueKey('kss-app-logo-preview'));
          expect(tester.widget<KssLogoImage>(preview).source, replacement);
          final image = tester.widget<KssImage>(
            find.descendant(of: preview, matching: find.byType(KssImage)),
          );
          expect(image.fit, BoxFit.contain);
          await tester.tap(find.byKey(const ValueKey('kss-app-done')));
          await tester.pumpAndSettle();
          expect(saved!['icon_image'], replacement);
          expect(saved!['cover_image'], cover);
          await tester.tap(find.byKey(const ValueKey('kss-app-remove-logo')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('kss-app-done')));
          await tester.pumpAndSettle();
          expect(saved!['icon_image'], '');
          expect(saved!['cover_image'], cover);
          expect(preview, findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'save waits for upload; failure and cancellation retain the logo',
    (tester) async {
      final response = Completer<http.Response>();
      var uploads = 0;
      await editor(
        tester,
        api: client((r) {
          uploads++;
          return response.future;
        }),
        save: (_) async => fail('Save must be disabled during upload'),
      );
      final upload = find.byKey(const ValueKey('kss-app-upload-logo'));
      await tester.tap(upload);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('kss-app-artwork-uploading')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('kss-app-done')))
            .onPressed,
        isNull,
      );
      response.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kss-app-error')), findsOneWidget);
      expect(
        tester
            .widget<KssLogoImage>(
              find.byKey(const ValueKey('kss-app-logo-preview')),
            )
            .source,
        original,
      );
      picker.cancel = true;
      await tester.tap(upload);
      await tester.pumpAndSettle();
      expect(uploads, 1);
      expect(
        tester
            .widget<KssLogoImage>(
              find.byKey(const ValueKey('kss-app-logo-preview')),
            )
            .source,
        original,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('kss-app-done')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a custom logo takes priority over the Taxiu default', (
    tester,
  ) async {
    const app = WorkspaceAppDefinition(
      id: 'kss-taxi',
      name: 'Taxiu',
      description: '',
      path: '/KSS',
      icon: Icons.local_taxi,
      colors: [Colors.black, Colors.grey],
      iconImage: original,
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: KssAppIcon(app))),
    );
    expect(find.byType(KssLogoImage), findsOneWidget);
    expect(find.text('T'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
