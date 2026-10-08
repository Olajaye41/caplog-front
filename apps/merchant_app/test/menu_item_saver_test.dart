import 'dart:convert';
import 'dart:io';

import 'package:core/api_client.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/services/menu_item_saver.dart';

/// Records every request the saver makes and answers with the shapes the server returns.
class _RecordingClient extends http.BaseClient {
  _RecordingClient({this.failOptions = false});

  /// Answers the option-groups call with an error, as the server does when a group breaks a rule.
  final bool failOptions;
  final List<_Recorded> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    Map<String, dynamic> body = {};
    if (request is http.MultipartRequest) {
      body = {...request.fields, 'files': request.files.map((f) => f.field).toList()};
    } else if (request is http.Request && request.body.isNotEmpty) {
      body = jsonDecode(request.body) as Map<String, dynamic>;
    }
    requests.add(_Recorded(request.method, path, body));

    if (failOptions && path.endsWith('/option-groups')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'message': 'Too many options'}))),
        422,
        headers: {'content-type': 'application/json'},
      );
    }

    Map<String, dynamic> reply = {};
    if (path == '/merchant/menu') {
      reply = {'item': {'id': 7}};
    } else if (path.endsWith('/option-groups')) {
      // Server returns groups and options in sort order, with real ids.
      reply = {
        'item': {
          'option_groups': [
            {
              'sort_order': 0,
              'options': [
                {'id': 101, 'sort_order': 0},
                {'id': 102, 'sort_order': 1},
              ],
            },
          ],
        },
      };
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _Recorded {
  final String method;
  final String path;
  final Map<String, dynamic> body;
  const _Recorded(this.method, this.path, this.body);
}

MenuItemOptionGroup _sizeGroup() => MenuItemOptionGroup(
      id: -1,
      name: 'Size',
      displayType: 'chips',
      minSelect: 1,
      maxSelect: 1,
      isVariantAxis: true,
      sortOrder: 0,
      options: [
        MenuItemOption(id: -2, name: 'Small', isAvailable: true, sortOrder: 0),
        MenuItemOption(id: -3, name: 'Large', isAvailable: true, sortOrder: 1),
      ],
    );

void main() {
  late _RecordingClient client;
  late MenuItemSaver saver;

  setUp(() {
    client = _RecordingClient();
    saver = MenuItemSaver(ApiClient(baseUrl: 'https://example.test', authToken: 't', client: client));
  });

  test('editing sends stock only for the figures that changed', () async {
    final unchanged = MenuItemVariant(
        id: 5, optionIds: const [-2], stockQuantity: 4, isAvailable: true, lowStock: false);
    final changed = MenuItemVariant(
        id: 6, optionIds: const [-3], stockQuantity: 9, isAvailable: true, lowStock: false);

    await saver.save(
      existingId: 7,
      fields: {'name': 'Tee'},
      options: MenuItemOptions(
        groups: [_sizeGroup()],
        variants: [unchanged, changed],
        trackStock: true,
        stockQuantity: 3,
        initialStockQuantity: 3,
        initialVariantStock: {5: 4, 6: 2},
      ),
    );

    final variantsCall = client.requests.singleWhere((r) => r.path.endsWith('/variants'));
    expect(variantsCall.body.containsKey('stock_quantity'), isFalse);
    final sent = (variantsCall.body['variants'] as List).cast<Map<String, dynamic>>();
    expect(sent[0].containsKey('stock_quantity'), isFalse);
    expect(sent[1]['stock_quantity'], 9);
  });

  test('when the options fail after the item is created, the item id is reported for a retry', () async {
    final failing = _RecordingClient(failOptions: true);
    final failingSaver =
        MenuItemSaver(ApiClient(baseUrl: 'https://example.test', authToken: 't', client: failing));

    await expectLater(
      failingSaver.save(fields: {'name': 'Tee'}, options: MenuItemOptions(groups: [_sizeGroup()])),
      throwsA(isA<MenuItemSaveIncomplete>().having((e) => e.itemId, 'itemId', 7)),
    );
  });

  test('a plain new item is one request', () async {
    final id = await saver.save(fields: {'name': 'Water', 'price': '300'});

    expect(id, 7);
    expect(client.requests, hasLength(1));
    expect(client.requests.single.method, 'POST');
    expect(client.requests.single.path, '/merchant/menu');
    expect(client.requests.single.body['name'], 'Water');
  });

  test('new groups go out without temporary ids, then variants use the real option ids', () async {
    final photo = File('${Directory.systemTemp.path}/saver_test_large.jpg')
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF]);
    final groups = [_sizeGroup()];
    final variant = MenuItemVariant(
      id: -1,
      optionIds: const [-2],
      isAvailable: true,
      lowStock: false,
    );

    await saver.save(
      fields: {'name': 'Tee', 'price': '5000'},
      options: MenuItemOptions(
        groups: groups,
        variants: [variant],
        trackStock: true,
        pendingImages: {-3: photo},
      ),
    );

    final paths = client.requests.map((r) => '${r.method} ${r.path}').toList();
    expect(paths, [
      'POST /merchant/menu',
      'PUT /merchant/menu/7/option-groups',
      'PUT /merchant/menu/7/variants',
      'POST /merchant/menu/options/102/image',
    ]);

    final groupsBody = client.requests[1].body['groups'] as List;
    final sentGroup = groupsBody.single as Map;
    expect(sentGroup['id'], isNull, reason: 'temporary group id must not be sent');
    final sentOptions = sentGroup['options'] as List;
    expect(sentOptions.map((o) => (o as Map)['id']), everyElement(isNull));

    final variantsBody = client.requests[2].body;
    expect(variantsBody['track_stock'], isTrue);
    final sentVariants = variantsBody['variants'] as List;
    expect((sentVariants.single as Map)['option_ids'], [101]);
  });

  test('editing always syncs groups and variants, even with none', () async {
    await saver.save(
      existingId: 42,
      fields: {'name': 'Tee', 'price': '5000'},
    );

    final paths = client.requests.map((r) => '${r.method} ${r.path}').toList();
    expect(paths, [
      'POST /merchant/menu/42',
      'PUT /merchant/menu/42/option-groups',
      'PUT /merchant/menu/42/variants',
    ]);
    expect(client.requests.first.body['_method'], 'PUT');
    expect(client.requests[1].body['groups'], isEmpty);
  });

  test('item-level stock quantity is sent only when there are no variant axes', () async {
    await saver.save(
      fields: {'name': 'Water', 'price': '300'},
      options: const MenuItemOptions(trackStock: true, stockQuantity: 15),
    );
    final plain = client.requests[1].body;
    expect(plain['track_stock'], isTrue);
    expect(plain['stock_quantity'], 15);

    client = _RecordingClient();
    saver = MenuItemSaver(ApiClient(baseUrl: 'https://example.test', authToken: 't', client: client));
    await saver.save(
      fields: {'name': 'Tee', 'price': '5000'},
      options: MenuItemOptions(
        groups: [_sizeGroup()],
        variants: const [],
        trackStock: true,
        stockQuantity: 15,
      ),
    );
    final withAxes = client.requests.firstWhere((r) => r.path.endsWith('/variants')).body;
    expect(withAxes.containsKey('stock_quantity'), isFalse);
  });

  test('acceptance is sent only when it changed, and blank clears it', () {
    final unchanged = <String, String>{};
    MenuItemSaver.applyAcceptance(unchanged, null, null);
    expect(unchanged, isEmpty);

    final turnedOn = <String, String>{};
    MenuItemSaver.applyAcceptance(turnedOn, true, null);
    expect(turnedOn['requires_acceptance'], '1');

    final turnedOff = <String, String>{};
    MenuItemSaver.applyAcceptance(turnedOff, null, true);
    expect(turnedOff['requires_acceptance'], '');

    final explicitFalse = <String, String>{};
    MenuItemSaver.applyAcceptance(explicitFalse, false, null);
    expect(explicitFalse['requires_acceptance'], '0');

    final alreadyTrue = <String, String>{};
    MenuItemSaver.applyAcceptance(alreadyTrue, true, true);
    expect(alreadyTrue, isEmpty);
  });
}
