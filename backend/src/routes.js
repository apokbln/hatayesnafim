const { Router } = require('express');

const router = Router();

router.use('/meta', require('./modules/meta/meta.routes'));
router.use('/auth', require('./modules/auth/auth.routes'));
router.use('/merchant', require('./modules/merchant/merchant.routes'));
router.use('/uploads', require('./modules/uploads/upload.routes'));
router.use('/reports', require('./modules/reports/report.routes'));
router.use('/events', require('./modules/stats/events.routes'));
router.use('/client-errors', require('./modules/stats/client-errors.routes'));
router.use('/admin', require('./modules/admin/admin.routes'));
router.use('/', require('./modules/public/public.routes')); // /campaigns, /shops

module.exports = router;
