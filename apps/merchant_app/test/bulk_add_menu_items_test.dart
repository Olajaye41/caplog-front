import 'dart:convert';
import 'package:core/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/screens/bulk_add_menu_items_screen.dart';

class _MockHttpClient extends http.BaseClient {
  final List<Map<String, dynamic>> recordedRequests = [];
  int failOnCall = -1; // -1 means never fail

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.MultipartRequest) {
      recordedRequests.add(Map<String, dynamic>.from(request.fields));
    } else if (request is http.Request && request.body.isNotEmpty) {
      recordedRequests.add(jsonDecode(request.body) as Map<String, dynamic>);
    } else {
      recordedRequests.add({'url': request.url.toString()});
    }

    final callIndex = recordedRequests.length;
    if (failOnCall == callIndex) {
      return http.StreamedResponse(
        Stream.value(
            utf8.encode(jsonEncode({'message': 'Server error item $callIndex'}))),
        500,
        headers: {'content-type': 'application/json'},
      );
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode(
          jsonEncode({'item': {'id': callIndex}}))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget createTestWidget({ApiClient? apiClient}) {
    return MaterialApp(
      home: BulkAddMenuItemsScreen(apiClient: apiClient),
    );
  }

  void setLargeViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('renders BulkAddMenuItemsScreen with initial rows and header',
      (tester) async {
    setLargeViewport(tester);
    await tester.pumpWidget(createTestWidget());
    await tester.pumpAndSettle();

    expect(find.text('Bulk Add Items'), findsOneWidget);
    expect(find.text('Import sheet'), findsOneWidget);
    expect(find.text('Template'), findsOneWidget);
    expect(find.text('New Item #1'), findsOneWidget);
    expect(find.text('New Item #2'), findsOneWidget);
    expect(find.text('Add Another Item Row'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_upload_rounded), findsOneWidget);
  });

  testWidgets('can add and remove draft item rows', (tester) async {
    setLargeViewport(tester);
    await tester.pumpWidget(createTestWidget());
    await tester.pumpAndSettle();

    // Initially 2 rows
    expect(find.text('New Item #1'), findsOneWidget);
    expect(find.text('New Item #2'), findsOneWidget);
    expect(find.text('New Item #3'), findsNothing);

    // Tap Add Another Item Row
    await tester.tap(find.text('Add Another Item Row'));
    await tester.pumpAndSettle();

    expect(find.text('New Item #3'), findsOneWidget);

    // Remove row 3
    final deleteButtons = find.byIcon(Icons.delete_outline_rounded);
    expect(deleteButtons, findsNWidgets(3));
    await tester.tap(deleteButtons.last);
    await tester.pumpAndSettle();

    expect(find.text('New Item #3'), findsNothing);
    expect(find.text('New Item #2'), findsOneWidget);
  });

  testWidgets(
      'shows validation errors when rows have missing name or invalid price',
      (tester) async {
    setLargeViewport(tester);
    await tester.pumpWidget(createTestWidget());
    await tester.pumpAndSettle();

    // Both initial rows are blank - tap upload button
    await tester.tap(find.byIcon(Icons.cloud_upload_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Item name is required'), findsWidgets);
    expect(find.text('Please fix the errors highlighted on invalid rows'),
        findsOneWidget);
  });

  testWidgets('successfully submits valid batch of items', (tester) async {
    setLargeViewport(tester);
    final mockHttp = _MockHttpClient();
    final apiClient = ApiClient(
      baseUrl: 'https://example.test',
      authToken: 'mock-token',
      client: mockHttp,
    );

    await tester.pumpWidget(createTestWidget(apiClient: apiClient));
    await tester.pumpAndSettle();

    final nameFields = find.widgetWithText(TextField, 'Item Name *');
    final priceFields = find.widgetWithText(TextField, 'Price (₦) *');

    // Fill row 1
    await tester.enterText(nameFields.at(0), 'Jollof Rice');
    await tester.enterText(priceFields.at(0), '2500');

    // Fill row 2
    await tester.enterText(nameFields.at(1), 'Fried Chicken');
    await tester.enterText(priceFields.at(1), '1800');
    await tester.pumpAndSettle();

    // Submit
    await tester.tap(find.byIcon(Icons.cloud_upload_rounded));
    await tester.pump(); // Start upload
    await tester.pumpAndSettle();

    expect(mockHttp.recordedRequests.length, 2);
    expect(mockHttp.recordedRequests[0]['name'], 'Jollof Rice');
    expect(mockHttp.recordedRequests[0]['price'], '2500.0');
    expect(mockHttp.recordedRequests[1]['name'], 'Fried Chicken');
    expect(mockHttp.recordedRequests[1]['price'], '1800.0');
  });

  testWidgets('retains failed rows on partial upload failure', (tester) async {
    setLargeViewport(tester);
    final mockHttp = _MockHttpClient();
    mockHttp.failOnCall = 2; // Second item fails
    final apiClient = ApiClient(
      baseUrl: 'https://example.test',
      authToken: 'mock-token',
      client: mockHttp,
    );

    await tester.pumpWidget(createTestWidget(apiClient: apiClient));
    await tester.pumpAndSettle();

    final nameFields = find.widgetWithText(TextField, 'Item Name *');
    final priceFields = find.widgetWithText(TextField, 'Price (₦) *');

    // Fill row 1
    await tester.enterText(nameFields.at(0), 'Item One');
    await tester.enterText(priceFields.at(0), '1000');

    // Fill row 2
    await tester.enterText(nameFields.at(1), 'Item Two');
    await tester.enterText(priceFields.at(1), '2000');
    await tester.pumpAndSettle();

    // Submit
    await tester.tap(find.byIcon(Icons.cloud_upload_rounded));
    await tester.pump();
    await tester.pumpAndSettle();

    // Row 1 succeeded and was removed; Row 2 failed and remains
    expect(find.text('Item One'), findsNothing);
    expect(find.text('Item Two'), findsWidgets);
    expect(find.textContaining('1 added. 1 items failed'), findsOneWidget);
  });
}
