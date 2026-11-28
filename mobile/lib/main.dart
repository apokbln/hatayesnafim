// Mobil uygulama (Müşteri + Esnaf) — veri katmanı Supabase
//   flutter run
//   flutter run --dart-define-from-file=env.json   (farklı Supabase projesi / yasal metin adresi için)
import 'app/app.dart';
import 'app/bootstrap.dart';
import 'app/router/app_router.dart';
import 'core/push/push_service.dart';
import 'features/system/app_gate.dart';

void main() => bootstrap(
      HatayApp(
        title: 'Hatay Mobil Esnafım',
        routerProvider: appRouterProvider,
        gate: (child) => AppGate(child: child), // bakım modu / zorunlu güncelleme
      ),
      onStarted: PushService.start, // FCM push bildirimleri
    );
