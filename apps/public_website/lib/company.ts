import type { ContactView } from './types';

/** Abra Travels' own details, as given by the owner. What admin saves in Content, Contact details wins. */
export const COMPANY = {
  website: 'www.booking.abra-travels.com',
  phone: '+91 96867 74946',
  whatsapp: '+91 96867 74946',
  emails: ['support@booking.abra-travels.com', 'support@abra-travels.com'],
  address: '#209, 2nd Main, Kasturinagar, Bengaluru – 560043',
  social: [
    ['Facebook', 'https://www.facebook.com/profile.php?id=61572641843752'],
    ['Instagram', 'https://www.instagram.com/abra.tours_travels_?igsh=MXJleXl1Z3ozYWN0dA%3D%3D'],
    ['LinkedIn', 'https://www.linkedin.com/company/abra-tours-travels/'],
    ['YouTube', 'https://www.youtube.com/@AbraToursandTravels'],
    ['X', 'https://x.com/ABRA_TT?t=uHwONJI785gQqojdLu510Q&s=08'],
  ],
} as const;

export function companyContact(saved?: ContactView) {
  return {
    phone: saved?.phone || COMPANY.phone,
    whatsapp: saved?.whatsapp || COMPANY.whatsapp,
    emails: saved?.email ? [saved.email] : [...COMPANY.emails],
    address: saved?.address || COMPANY.address,
  };
}
