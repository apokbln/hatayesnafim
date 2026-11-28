const authService = require('./auth.service');
const { sendOk, sendCreated } = require('../../utils/response');

// Express 5: async handler'lardaki hatalar otomatik olarak errorHandler'a iletilir.

exports.register = async (req, res) => {
  sendCreated(res, await authService.registerCustomer(req.validated.body));
};

exports.registerMerchant = async (req, res) => {
  sendCreated(res, await authService.registerMerchant(req.validated.body));
};

exports.login = async (req, res) => {
  sendOk(res, await authService.login(req.validated.body));
};

exports.refresh = async (req, res) => {
  sendOk(res, await authService.refresh(req.validated.body.refreshToken));
};

exports.logout = async (req, res) => {
  await authService.logout(req.user._id);
  sendOk(res, { loggedOut: true });
};

exports.me = async (req, res) => {
  sendOk(res, await authService.getMe(req.user));
};

exports.updateMe = async (req, res) => {
  sendOk(res, await authService.updateMe(req.user, req.validated.body));
};

exports.changePassword = async (req, res) => {
  sendOk(res, await authService.changePassword(req.user._id, req.validated.body));
};

exports.deleteAccount = async (req, res) => {
  await authService.deleteAccount(req.user._id, req.validated.body.password);
  sendOk(res, { deleted: true });
};

exports.acceptTerms = async (req, res) => {
  sendOk(res, await authService.acceptTerms(req.user));
};

exports.forgotPassword = async (req, res) => {
  await authService.requestPasswordReset(req.validated.body);
  // Hesap olsun olmasın aynı yanıt (e-posta taramasına karşı)
  sendOk(res, { sent: true });
};

exports.resetPassword = async (req, res) => {
  await authService.resetPassword(req.validated.body);
  sendOk(res, { reset: true });
};
