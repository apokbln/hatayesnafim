const { z } = require('zod');
const { DISTRICT_KEYS, CATEGORY_KEYS } = require('../../config/constants');
const { businessPhone } = require('../auth/auth.schemas');
const { objectId, optionalText, nonEmpty, NON_EMPTY_MSG } = require('../../utils/validators');

const updateShop = z
  .object({
    name: z.string().trim().min(2, 'İşletme adı en az 2 karakter olmalı').max(80),
    category: z.enum(CATEGORY_KEYS, { message: 'Geçerli bir kategori seçin' }),
    district: z.enum(DISTRICT_KEYS, { message: 'Geçerli bir ilçe seçin' }),
    neighborhood: optionalText(60),
    address: z.string().trim().min(10, 'Açık adres en az 10 karakter olmalı').max(300),
    phone: businessPhone,
    whatsapp: businessPhone.nullable(),
    description: optionalText(500),
  })
  .partial()
  .refine(nonEmpty, NON_EMPTY_MSG);

const image = z.object({
  url: z.string().trim().min(1).max(500),
  publicId: z.string().trim().max(300).nullable().optional(),
});

const price = z.number({ message: 'Fiyat sayı olmalı' }).min(0).max(1_000_000).nullable().optional();

const campaignFields = {
  title: z.string().trim().min(3, 'Başlık en az 3 karakter olmalı').max(100),
  description: optionalText(1000),
  oldPrice: price,
  newPrice: price,
  unit: optionalText(20),
  image: image.nullable().optional(),
  startsAt: z.coerce.date().optional(),
  endsAt: z.coerce.date({ message: 'Geçerli bir bitiş tarihi girin' }),
  isPublished: z.boolean().optional(),
};

const createCampaign = z.object(campaignFields);
const updateCampaign = z.object(campaignFields).partial().refine(nonEmpty, NON_EMPTY_MSG);

const campaignListQuery = z.object({
  status: z.enum(['active', 'scheduled', 'expired', 'unpublished', 'all']).default('active'),
});

const publish = z.object({ isPublished: z.boolean() });

const duplicate = z.object({
  startsAt: z.coerce.date().optional(),
  endsAt: z.coerce.date().optional(),
});

const idParam = z.object({ id: objectId });

module.exports = { updateShop, createCampaign, updateCampaign, campaignListQuery, publish, duplicate, idParam };
