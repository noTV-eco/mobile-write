import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/ink/model.dart';

InkStroke stroke([String id = 's']) => InkStroke(
  id: id,
  tool: 'pen',
  color: '#202124',
  alpha: 1,
  width: 4,
  points: [const InkPoint(0, 0, .5, 0, 0), const InkPoint(100, 0, .8, .2, 10)],
  ts: 123,
);

Map<String, dynamic> roundTrip(Map<String, dynamic> j) =>
    (jsonDecode(jsonEncode(InkPage.fromJson(j).toJson())) as Map).cast<String, dynamic>();

void main() {
  final full = <String, dynamic>{
    'id': 'p1',
    'notebookId': 'n1',
    'rev': 7,
    'paper': {'template': 'cornell', 'size': {'w': 612, 'h': 792}, 'color': '#FFF8E7', 'margin': 12},
    'background': {'type': 'pdf', 'assetId': 'a' * 64, 'pageIndex': 3, 'crop': [0, 0, 1, 1]},
    'strokes': [
      {
        'id': 's1', 't': 'brush', 'c': '#3157C8', 'a': 0.9, 'w': 5.5,
        'p': [[1.5, 2.25, 0.4, 0.7, 120], [3, 4, 0.6, 0.71, 8, 'future']],
        'ts': 1700000000000, 'shape': 'line', 'layer': 2, 'futureKey': {'x': 1},
      },
    ],
    'objects': [
      {'id': 'o1', 'type': 'text', 'x': 10, 'y': 20, 'w': 200, 'h': 40, 'rot': 0.1,
        'runs': [{'text': 'Hallo', 'bold': true}], 'font': 'serif', 'size': 18, 'color': '#202124'},
      {'id': 'o2', 'type': 'hologram', 'x': 0, 'y': 0, 'w': 1, 'h': 1, 'rot': 0, 'beam': 'blue'},
      {'id': 'o3', 'type': 'tape', 'x': 5, 'y': 5, 'w': 50, 'h': 10, 'rot': 0, 'hidden': true},
    ],
    'recognizedText': 'Hallo Welt',
    'audioMarks': [{'assetId': 'b' * 64, 'startedAt': 1700000000000, 'offsetMs': 0, 'codec': 'aac'}],
    'updatedAt': '2026-12-09T10:00:00.000Z',
    'serverOnly': [1, 2, 3],
  };

  test('Ink v1 page round-trips every field, unknown keys included', () {
    expect(roundTrip(full), full);
  });

  test('gzip encoding round-trips', () {
    final page = InkPage.fromJson(full);
    expect(jsonEncode(InkPage.decode(page.encode()).toJson()), jsonEncode(page.toJson()));
  });

  test('minimal page gets contract defaults', () {
    final p = InkPage.fromJson({'id': 'x', 'notebookId': 'n'});
    final j = p.toJson();
    expect(j['paper'], {'template': 'blank', 'size': {'w': 595, 'h': 842}, 'color': '#FFFFFF'});
    expect(j['background'], {'type': 'none'});
    expect(j['strokes'], isEmpty);
    expect(j.containsKey('audioMarks'), isFalse);
  });

  test('infinite page keeps h:null', () {
    final p = InkPage(id: 'x', notebookId: 'n', paper: Paper(size: PaperSize.infiniteA4));
    expect(roundTrip(p.toJson())['paper']['size'], {'w': 595, 'h': null});
    expect(p.heightFor(), greaterThanOrEqualTo(842));
  });

  test('prototype "dotted" template migrates to "dot"', () {
    expect(InkPage.fromJson({'id': 'x', 'notebookId': 'n', 'paper': {'template': 'dotted'}}).template, 'dot');
  });

  test('point validation rejects bad pressure, negative or fractional dt', () {
    expect(() => InkPoint.fromJson([0, 0, 2, 0, 0]), throwsFormatException);
    expect(() => InkPoint.fromJson([0, 0, .5, 0, 1.5]), throwsFormatException);
    expect(() => InkPoint.fromJson([0, 0, .5, 0, -1]), throwsFormatException);
    expect(() => InkPoint.fromJson([0, 0, .5]), throwsFormatException);
  });

  test('stroke validation rejects unknown tools and bad colours', () {
    expect(() => InkStroke.fromJson(stroke().toJson()..['t'] = 'crayon'), throwsFormatException);
    expect(() => InkStroke.fromJson(stroke().toJson()..['c'] = 'red'), throwsFormatException);
    expect(() => InkStroke.fromJson(stroke().toJson()..['w'] = 0), throwsFormatException);
  });

  test('input points are quantised so serialisation is stable', () {
    final p = InkPoint.input(1.23456, 2.34567, 0.55555, 0.123456, 5);
    expect(p.toJson(), [1.23, 2.35, 0.556, 0.123, 5]);
    expect(InkPoint.fromJson(jsonDecode(jsonEncode(p.toJson())) as List).toJson(), p.toJson());
  });

  test('deepCopy with new id resets rev and keeps content', () {
    final p = InkPage.fromJson(full);
    final c = p.deepCopy(id: 'p2');
    expect(c.id, 'p2');
    expect(c.rev, 0);
    expect(c.strokes.single.toJson(), p.strokes.single.toJson());
  });

  test('object helpers read text runs and bounds with rotation', () {
    final p = InkPage.fromJson(full);
    expect(p.objects.first.text, 'Hallo');
    final o = InkObject(id: 'r', type: 'text', x: 0, y: 0, w: 100, h: 20, rot: 1.5707963);
    expect(o.bounds.width, closeTo(20, 0.01));
  });

  test('paper size presets and rotation', () {
    expect(PaperSize.letter.presetName, 'letter');
    expect(PaperSize.a4.rotated.presetName, 'a4');
    expect(PaperSize.a4.rotated.landscape, isTrue);
    expect(PaperSize.infiniteA4.rotated, PaperSize.infiniteA4);
  });

  test('colour helpers', () {
    expect(colorToHex(parseHexColor('#3157c8')), '#3157C8');
    expect(newId(), hasLength(16));
    expect(newId() == newId(), isFalse);
  });
}
