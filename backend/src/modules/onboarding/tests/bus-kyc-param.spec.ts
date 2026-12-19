import { BusKycParamDto } from '../kyc_client_manage';

/** `/client/kyc/buses/:busId` opens by id (old links) or by registration number (readable links). */
describe('bus KYC address', () => {
  const parse = (busId: string) => BusKycParamDto.zodSchema.safeParse({ busId });

  it('accepts a database id as before', () => {
    expect(parse('6b18dc108dc9732c71226fd3')).toEqual({ success: true, data: { busId: '6b18dc108dc9732c71226fd3' } });
  });

  it('accepts a registration number and writes it the way buses are stored', () => {
    expect(parse('ka 01-ab 1234').data?.busId).toBe('KA01AB1234');
  });

  it('refuses anything else', () => {
    expect(parse('../x').success).toBe(false);
    expect(parse('').success).toBe(false);
  });
});
