const mongoose = require('mongoose');
const bcrypt = require('bcryptjs');
const { ROLES } = require('../config/constants');

const TR_MOBILE_REGEX = /^(\+90|0)?5\d{9}$/;

const userSchema = new mongoose.Schema(
  {
    name: { type: String, required: [true, 'Ad soyad zorunludur'], trim: true, maxlength: 80 },
    email: {
      type: String,
      required: [true, 'E-posta zorunludur'],
      unique: true,
      lowercase: true,
      trim: true,
      match: [/^\S+@\S+\.\S+$/, 'Geçerli bir e-posta girin'],
    },
    phone: {
      type: String,
      trim: true,
      match: [TR_MOBILE_REGEX, 'Geçerli bir cep telefonu girin (05XX XXX XX XX)'],
    },
    password: { type: String, required: true, minlength: 8, select: false },
    role: {
      type: String,
      enum: Object.values(ROLES),
      default: ROLES.CUSTOMER,
      index: true,
    },
    // Admin bir hesabı tamamen kapatmak isterse (ör. kötüye kullanım)
    isActive: { type: Boolean, default: true },
    // Admin geçici şifre atadığında true olur; kullanıcı yeni şifre belirleyene kadar uygulama onu şifre ekranına yönlendirir
    mustChangePassword: { type: Boolean, default: false },
    // Artırıldığında o kullanıcının tüm refresh token'ları geçersiz olur (logout-all, şifre değişimi)
    tokenVersion: { type: Number, default: 0, select: false },
    lastLoginAt: { type: Date },
    // "Şifremi unuttum" kodu (kodun kendisi değil, özeti saklanır)
    passwordReset: {
      type: new mongoose.Schema(
        { codeHash: String, expiresAt: Date, attempts: { type: Number, default: 0 }, sentAt: Date },
        { _id: false }
      ),
      select: false,
    },
    // Kullanım Koşulları kabulü (KVKK aydınlatması ayrıca sunulur; bu bir açık rıza değildir)
    legal: {
      termsVersion: { type: String },
      termsAcceptedAt: { type: Date },
    },
  },
  {
    timestamps: true,
    toJSON: {
      virtuals: true,
      transform: (_doc, ret) => {
        delete ret.password;
        delete ret.tokenVersion;
        delete ret.passwordReset;
        delete ret.__v;
        return ret;
      },
    },
  }
);

userSchema.pre('save', async function hashPassword() {
  if (!this.isModified('password')) return;
  this.password = await bcrypt.hash(this.password, 12);
});

userSchema.methods.comparePassword = function comparePassword(candidate) {
  // Not: sorguda .select('+password') kullanılmalı
  return bcrypt.compare(candidate, this.password);
};

module.exports = mongoose.model('User', userSchema);
