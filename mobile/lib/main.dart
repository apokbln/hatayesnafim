// Mobil uygulama (Müşteri + Esnaf)
//   flutter run
//   flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000/api/v1   (gerçek telefon)
import 'app/app.dart';
import 'app/bootstrap.dart';
import 'app/router/app_router.dart';

void main() => bootstrap(HatayApp(title: 'Hatay Mobil Esnafım', routerProvider: appRouterProvider));
