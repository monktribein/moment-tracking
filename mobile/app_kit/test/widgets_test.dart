import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget body) => MaterialApp(home: Scaffold(body: body));

/// A screen of this size, until the test ends.
void _screen(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

class _Counted extends StatefulWidget {
  const _Counted(this.name, this.built);

  final String name;
  final List<String> built;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.built.add(widget.name);
  }

  @override
  Widget build(BuildContext context) => Text(widget.name);
}

void main() {
  group('search', () {
    testWidgets('reports once, after the typing stops', (tester) async {
      final asked = <String>[];
      await tester.pumpWidget(_app(SearchField(onSearch: asked.add)));
      for (final text in ['s', 'sh', 'sha', 'shar ']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(asked, isEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      expect(asked, ['shar']);
      // Only a space more: nothing new to search for.
      await tester.enterText(find.byType(TextField), 'shar  ');
      await tester.pump(const Duration(seconds: 1));
      expect(asked, ['shar']);
    });

    testWidgets('the clear button and the search key report at once', (tester) async {
      final asked = <String>[];
      await tester.pumpWidget(_app(SearchField(onSearch: asked.add)));
      expect(find.byIcon(Icons.clear), findsNothing);
      await tester.enterText(find.byType(TextField), 'ram');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(asked, ['ram']);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.clear));
      expect(asked, ['ram', '']);
      await tester.pump(const Duration(seconds: 1));
      expect(asked, ['ram', '']);
      expect(find.byIcon(Icons.clear), findsNothing);
    });

    testWidgets('leaving the page while typing reports nothing', (tester) async {
      final asked = <String>[];
      await tester.pumpWidget(_app(SearchField(onSearch: asked.add)));
      await tester.enterText(find.byType(TextField), 'ram');
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pump(const Duration(seconds: 1));
      expect(asked, isEmpty);
    });
  });

  group('loading shapes', () {
    testWidgets('fill any screen without an error and say only "Loading"', (tester) async {
      final sound = tester.ensureSemantics();
      for (final size in const [Size(320, 480), Size(1280, 800)]) {
        _screen(tester, size);
        for (final shape in const [SkeletonList(), SkeletonList(rows: 3, picture: false, lines: 2), SkeletonGrid(count: 6, columns: 3), SkeletonPage()]) {
          await tester.pumpWidget(_app(shape));
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull, reason: '$shape on $size');
          expect(find.bySemanticsLabel('Loading'), findsOneWidget);
        }
        await tester.pumpWidget(_app(ListView(children: const [Text('Top'), SkeletonList(rows: 4, inList: true), Text('End')])));
        expect(tester.takeException(), isNull);
      }
      sound.dispose();
    });

    testWidgets('stand still on a phone that asks for less motion', (tester) async {
      await tester.pumpWidget(MediaQuery(data: const MediaQueryData(disableAnimations: true), child: _app(const SkeletonList())));
      // Would never settle with an endless animation on the screen.
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonBox), findsWidgets);
    });
  });

  testWidgets('a picture that cannot be loaded leaves an icon in a box of the same size', (tester) async {
    await tester.pumpWidget(_app(const Center(child: NetPhoto('https://pictures.test/a.webp', width: 88, height: 66))));
    expect(tester.getSize(find.byType(NetPhoto)), const Size(88, 66));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(tester.getSize(find.byType(NetPhoto)), const Size(88, 66));
  });

  testWidgets('a picture is unpacked in about the size it is shown in', (tester) async {
    await tester.pumpWidget(MediaQuery(data: const MediaQueryData(devicePixelRatio: 2), child: const Directionality(textDirection: TextDirection.ltr, child: Center(child: NetPhoto('https://pictures.test/a.webp', width: 100, height: 50)))));
    final provider = tester.widget<Image>(find.byType(Image)).image;
    expect(provider, isA<ResizeImage>().having((r) => r.width, 'width', 320));
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('tabs are built when they are opened and keep their place', (tester) async {
    final built = <String>[];
    final index = ValueNotifier(0);
    await tester.pumpWidget(_app(ValueListenableBuilder(
      valueListenable: index,
      builder: (_, i, _) => FadeTabs(index: i, count: 3, builder: (t) => _Counted(['Home', 'Leads', 'Me'][t], built)),
    )));
    expect(built, ['Home']);
    index.value = 2;
    await tester.pumpAndSettle();
    expect(built, ['Home', 'Me']);
    expect(find.text('Me'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    index.value = 0;
    await tester.pumpAndSettle();
    expect(built, ['Home', 'Me']);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('a tablet shows the app in the middle, an upright phone in full', (tester) async {
    Future<(double, double)> widths(Size size) async {
      _screen(tester, size);
      late double told;
      await tester.pumpWidget(MaterialApp(
        builder: (_, child) => CentredApp(child: child!),
        home: Builder(builder: (context) {
          told = MediaQuery.sizeOf(context).width;
          return const Scaffold(body: SizedBox.expand(key: Key('body')));
        }),
      ));
      return (tester.getSize(find.byKey(const Key('body'))).width, told);
    }

    expect(await widths(const Size(400, 800)), (400, 400));
    expect(await widths(const Size(1280, 800)), (840, 840));
    expect(tester.getTopLeft(find.byKey(const Key('body'))).dx, 220);
  });
}
