const { Router } = require('express');
const ctrl = require('./auth.controller');
const schemas = require('./auth.schemas');
const validate = require('../../middlewares/validate');
const { authenticate } = require('../../middlewares/auth');
const { authLimiter, passwordResetLimiter } = require('../../middlewares/rateLimit');

const router = Router();

router.post('/register', authLimiter, validate({ body: schemas.register }), ctrl.register);
router.post('/register-merchant', authLimiter, validate({ body: schemas.registerMerchant }), ctrl.registerMerchant);
router.post('/login', authLimiter, validate({ body: schemas.login }), ctrl.login);
router.post('/forgot-password', passwordResetLimiter, validate({ body: schemas.forgotPassword }), ctrl.forgotPassword);
router.post('/reset-password', authLimiter, validate({ body: schemas.resetPassword }), ctrl.resetPassword);
router.post('/refresh', validate({ body: schemas.refresh }), ctrl.refresh);

router.post('/logout', authenticate, ctrl.logout);
router.get('/me', authenticate, ctrl.me);
router.patch('/me', authenticate, validate({ body: schemas.updateMe }), ctrl.updateMe);
router.patch('/me/password', authenticate, validate({ body: schemas.changePassword }), ctrl.changePassword);
// Hesap silme: DELETE gövdesi bazı istemcilerde sorun çıkardığı için POST
router.post('/me/accept-terms', authenticate, ctrl.acceptTerms);
router.post('/me/delete', authLimiter, authenticate, validate({ body: schemas.deleteAccount }), ctrl.deleteAccount);

module.exports = router;
