const path = require('path');
const fs = require('fs');
const express = require('express');
const helmet = require('helmet');
const cors = require('cors');
const morgan = require('morgan');
const mongoose = require('mongoose');

const env = require('./config/env');
const routes = require('./routes');
const { apiLimiter } = require('./middlewares/rateLimit');
const { notFoundHandler, errorHandler } = require('./middlewares/errorHandler');
const { LOCAL_DIR } = require('./services/storage.service');

const app = express();

app.set('trust proxy', 1); // Render/Railway/Nginx arkasında doğru IP (rate limit için)
app.disable('x-powered-by');

// Web yönetim paneli (Flutter web derlemesi): http://<sunucu>:4000/admin
// Derleme: mobile klasöründe → flutter build web -t lib/main_admin.dart --base-href /admin/
// Panel API ile aynı adresten açıldığı için CORS ayarı gerekmez; telefondan IP ile de açılabilir.
const ADMIN_WEB_DIR = path.resolve(process.env.ADMIN_WEB_DIR || path.join(__dirname, '..', '..', 'mobile', 'build', 'web'));
if (fs.existsSync(path.join(ADMIN_WEB_DIR, 'index.html'))) {
  app.use(
    '/admin',
    // Flutter web; CanvasKit/yazı tiplerini Google sunucularından yükler, wasm ve worker kullanır → CSP kapalı
    helmet({ contentSecurityPolicy: false, crossOriginEmbedderPolicy: false }),
    express.static(ADMIN_WEB_DIR, {
      index: 'index.html',
      setHeaders: (res, file) => {
        // Yeni derleme yüklendiğinde eski sürüm önbellekte kalmasın
        if (/index\.html$|flutter_service_worker\.js$|flutter_bootstrap\.js$|version\.json$/.test(file)) {
          res.setHeader('Cache-Control', 'no-cache');
        }
      },
    })
  );
  app.get('/admin', (_req, res) => res.redirect('/admin/'));
} else {
  app.get(['/admin', '/admin/*path'], (_req, res) =>
    res
      .status(404)
      .type('text/plain; charset=utf-8')
      .send('Yönetim paneli derlenmemiş.\nmobile klasöründe çalıştırın: flutter build web -t lib/main_admin.dart --base-href /admin/\nSonra backend\'i yeniden başlatın.')
  );
}

// Görsellerin başka origin'den (Flutter web admin) yüklenebilmesi için CORP 'cross-origin'
app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
// Cloudinary ayarlı değilse yerel olarak kaydedilen görseller.
// Görseller herkese açık olduğu için her adresten yüklenebilir (web admin paneli farklı porttan açılıyor).
app.use('/uploads', cors({ origin: '*' }), express.static(LOCAL_DIR, { maxAge: '7d', fallthrough: false }));

app.use(
  cors({
    // Mobil uygulama Origin göndermez; liste sadece web admin paneli için anlamlıdır.
    origin: env.corsOrigins.length ? env.corsOrigins : true,
    credentials: false,
  })
);
app.use(express.json({ limit: '1mb' }));
if (!env.isProd) app.use(morgan('dev'));


app.get('/api/v1/health', (_req, res) => {
  const dbUp = mongoose.connection.readyState === 1;
  res.status(dbUp ? 200 : 503).json({
    success: dbUp,
    data: { status: dbUp ? 'ok' : 'degraded', db: dbUp ? 'up' : 'down', uptime: Math.round(process.uptime()) },
  });
});

// Yasal metinler (herkese açık web sayfaları)
app.use('/legal', require('./modules/legal/legal.routes'));

app.use('/api/v1', apiLimiter, routes);

app.use(notFoundHandler);
app.use(errorHandler);

module.exports = app;
