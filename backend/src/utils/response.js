/** Standart başarılı yanıt: { success: true, data, meta? } */
function sendOk(res, data, { status = 200, meta } = {}) {
  const body = { success: true, data };
  if (meta) body.meta = meta;
  return res.status(status).json(body);
}

function sendCreated(res, data) {
  return sendOk(res, data, { status: 201 });
}

module.exports = { sendOk, sendCreated };
