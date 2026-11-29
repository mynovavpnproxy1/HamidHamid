import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_vpn_app/app.dart';

void main() {
  testWidgets('renders the fixed NOVA splash branding', (tester) async {
    await tester.pumpWidget(const NovaVpnApp());

    expect(find.text('NOVA VPN'), findsOneWidget);
    expect(find.text('JEYRAN GROUP'), findsOneWidget);
    expect(find.text('300766'), findsOneWidget);
    expect(find.text('4.6.6.0'), findsOneWidget);
    expect(find.text('اتصال هوشمند، سریع و امن'), findsNothing);
    expect(find.byType(Image), findsOneWidget);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, const Color(0xFF080B20));
  });
}
