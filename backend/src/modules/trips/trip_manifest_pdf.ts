import { formatIndiaDayTime } from '../../common/format/india-time';
import { createHousePdf, HOUSE } from '../../common/pdf/abra_pdf_house';
import { type TripManifestView } from './trips_client_manage.service';

const { NAVY, BLUE, INK, MUTED, LINE, SOFT, GREEN, RED } = HOUSE;

const CHECK_WORDS: Record<string, { label: string; color: string }> = {
  CHECKED_IN: { label: 'Boarded', color: GREEN },
  NO_SHOW: { label: 'No-show', color: RED },
  NOT_YET: { label: 'Pending', color: MUTED },
};

interface TableCol {
  title: string;
  width: number;
  align?: 'left' | 'center' | 'right';
}

const COLS: TableCol[] = [
  { title: 'SEAT', width: 45, align: 'center' },
  { title: 'PASSENGER NAME', width: 165, align: 'left' },
  { title: 'AGE/SEX', width: 55, align: 'center' },
  { title: 'PNR', width: 80, align: 'left' },
  { title: 'PHONE', width: 95, align: 'left' },
  { title: 'BOARDING POINT', width: 165, align: 'left' },
  { title: 'CHECK-IN', width: 90, align: 'center' },
  { title: 'SIGN / REMARKS', width: 90, align: 'left' },
];

/**
 * Printable passenger manifest of one trip (A4 landscape):
 * Official Abra logo, trip code, route, bus registration, assigned driver,
 * departure in India time (Asia/Kolkata), tabular passenger list with Indian-language
 * font support, and summary totals (booked, boarded, no-show, pending, vacant).
 */
export function renderManifestPdf(view: TripManifestView, now = new Date()): Promise<Buffer> {
  const departureIST = view.trip.departureAt
    ? formatIndiaDayTime(view.trip.departureAt)
    : 'Not scheduled';

  // The house header band (the ticket's) and, on later pages, its slim band; the footer on every page
  const house = createHousePdf({
    title: `Passenger Manifest ${view.trip.code || ''}`,
    subject: `Trip ${view.trip.code || ''} - ${view.trip.route || ''}`,
    layout: 'landscape',
    now,
    footerNote: 'Abra Travels Conductor Copy  ·  Confidential Passenger Information  ·  Times in Asia/Kolkata (IST)',
    header: {
      subtitle: 'Passenger manifest & conductor check-in sheet',
      refLabel: view.trip.code ? 'TRIP' : 'TRIP MANIFEST',
      refValue: view.trip.code || '-',
    },
  });
  const { doc, fonts, left, right, inner } = house;
  // The columns keep their proportions inside the house margins
  const scale = inner / COLS.reduce((sum, col) => sum + col.width, 0);
  const cols = COLS.map((col) => ({ ...col, width: col.width * scale }));

  // Draw trip summary card (first page only)
  const drawTripCard = (topY: number): number => {
    const cardH = 40;
    doc.save().roundedRect(left, topY, inner, cardH, 6).lineWidth(0.8).fillAndStroke(SOFT, LINE).restore();

    const colW = inner / 4;
    const meta = [
      { label: 'ROUTE', value: view.trip.route || '-' },
      { label: 'DEPARTURE (IST)', value: departureIST },
      { label: 'BUS / VEHICLE', value: `${view.trip.bus || '-'}${view.trip.busType ? ' (' + view.trip.busType + ')' : ''}` },
      { label: 'ASSIGNED CAPTAIN', value: view.trip.driver || 'Not assigned' },
    ];

    meta.forEach((item, i) => {
      const mx = left + i * colW + 10;
      doc.font(fonts.bold).fontSize(7.5).fillColor(MUTED).text(item.label, mx, topY + 7, { lineBreak: false });
      doc.font(fonts.bold).fontSize(10).fillColor(INK).text(item.value, mx, topY + 20, { width: colW - 16, ellipsis: true, lineBreak: false });
    });

    return topY + cardH + 10;
  };

  // Table header row (drawn again on every page)
  const drawTableHeader = (topY: number): number => {
    const headerH = 20;
    doc.save().rect(left, topY, inner, headerH).fill(NAVY).restore();
    let cx = left;
    for (const col of cols) {
      doc.font(fonts.bold).fontSize(8).fillColor('#FFFFFF');
      doc.text(col.title, cx + 4, topY + 6, {
        width: col.width - 8,
        align: col.align ?? 'left',
        lineBreak: false,
      });
      cx += col.width;
    }
    return topY + headerH;
  };

  // First page setup
  let curY = drawTripCard(house.y - 6);
  curY = drawTableHeader(curY);

  const rowH = 20;
  const bookedCount = view.passengers.length;
  let boardedCount = 0;
  let noShowCount = 0;

  // One row per seat, in seat order: booked seats carry their passengers, the rest say "Vacant"
  type Passenger = TripManifestView['passengers'][number];
  const bySeat = new Map<string, Passenger[]>();
  for (const p of view.passengers) bySeat.set(p.seat, [...(bySeat.get(p.seat) ?? []), p]);
  const seatOrder = [...new Set([...(view.seats ?? []), ...bySeat.keys()])].sort((a, b) =>
    a.localeCompare(b, undefined, { numeric: true }),
  );
  const rows: Array<{ seat: string; passenger: Passenger | null }> = [];
  for (const seat of seatOrder) {
    const onSeat = bySeat.get(seat) ?? [];
    if (onSeat.length === 0) rows.push({ seat, passenger: null });
    for (const passenger of onSeat) rows.push({ seat, passenger });
  }

  for (let idx = 0; idx < rows.length; idx++) {
    const row = rows[idx];
    if (!row) continue;
    const p = row.passenger;

    // Page break check
    if (curY + rowH > house.bottom) {
      doc.save().lineWidth(0.8).strokeColor(LINE).moveTo(left, curY).lineTo(right, curY).stroke().restore();
      house.newPage();
      curY = drawTableHeader(house.y);
    }

    if (!p) {
      // Vacant seat: the number, "Vacant", blank columns and the sign box for the conductor
      if (idx % 2 === 1) {
        doc.save().rect(left, curY, inner, rowH).fill(SOFT).restore();
      }
      doc.save().lineWidth(0.5).strokeColor(LINE).moveTo(left, curY + rowH).lineTo(right, curY + rowH).stroke().restore();
      let vx = left;
      doc.font(fonts.bold).fontSize(9).fillColor(INK).text(row.seat, vx + 4, curY + 5, { width: cols[0]!.width - 8, align: 'center', lineBreak: false });
      vx += cols[0]!.width;
      doc.font(fonts.regular).fontSize(9).fillColor(MUTED).text('Vacant', vx + 4, curY + 5, { width: cols[1]!.width - 8, lineBreak: false });
      for (let c = 1; c < 7; c++) vx += cols[c]!.width;
      doc.save().roundedRect(vx + 6, curY + 2, cols[7]!.width - 12, rowH - 4, 3).lineWidth(0.5).strokeColor(LINE).stroke().restore();
      curY += rowH;
      continue;
    }

    if (p.checkIn === 'CHECKED_IN') boardedCount++;
    if (p.checkIn === 'NO_SHOW') noShowCount++;

    // Alternating background
    if (idx % 2 === 1) {
      doc.save().rect(left, curY, inner, rowH).fill(SOFT).restore();
    }
    doc.save().lineWidth(0.5).strokeColor(LINE).moveTo(left, curY + rowH).lineTo(right, curY + rowH).stroke().restore();

    const sexChar = p.gender ? p.gender.charAt(0).toUpperCase() : '-';
    const ageSex = `${p.age || '-'} / ${sexChar}`;
    const statusInfo = CHECK_WORDS[p.checkIn] ?? { label: p.checkIn || 'Pending', color: MUTED };

    let cx = left;
    // 1. Seat
    doc.font(fonts.bold).fontSize(9).fillColor(INK).text(p.seat, cx + 4, curY + 5, { width: cols[0]!.width - 8, align: 'center', lineBreak: false });
    cx += cols[0]!.width;

    // 2. Passenger Name (supports Indian languages via Noto font)
    doc.font(fonts.fontForText(p.name)).fontSize(9).fillColor(INK).text(p.name, cx + 4, curY + 5, { width: cols[1]!.width - 8, ellipsis: true, lineBreak: false });
    cx += cols[1]!.width;

    // 3. Age/Sex
    doc.font(fonts.regular).fontSize(8.5).fillColor(MUTED).text(ageSex, cx + 4, curY + 5, { width: cols[2]!.width - 8, align: 'center', lineBreak: false });
    cx += cols[2]!.width;

    // 4. PNR
    doc.font(fonts.bold).fontSize(8.5).fillColor(BLUE).text(p.pnr, cx + 4, curY + 5, { width: cols[3]!.width - 8, lineBreak: false });
    cx += cols[3]!.width;

    // 5. Phone
    doc.font(fonts.regular).fontSize(8.5).fillColor(INK).text(p.mobile || '-', cx + 4, curY + 5, { width: cols[4]!.width - 8, lineBreak: false });
    cx += cols[4]!.width;

    // 6. Boarding Point
    doc.font(fonts.regular).fontSize(8.5).fillColor(INK).text(p.boardingPoint || '-', cx + 4, curY + 5, { width: cols[5]!.width - 8, ellipsis: true, lineBreak: false });
    cx += cols[5]!.width;

    // 7. Check-in status
    doc.font(fonts.bold).fontSize(8.5).fillColor(statusInfo.color).text(statusInfo.label, cx + 4, curY + 5, { width: cols[6]!.width - 8, align: 'center', lineBreak: false });
    cx += cols[6]!.width;

    // 8. Sign / Remarks outline box
    doc.save().roundedRect(cx + 6, curY + 2, cols[7]!.width - 12, rowH - 4, 3).lineWidth(0.5).strokeColor(LINE).stroke().restore();

    curY += rowH;
  }

  if (rows.length === 0) {
    doc.save().rect(left, curY, inner, 36).fill(SOFT).restore();
    doc.font(fonts.regular).fontSize(10).fillColor(MUTED).text('No bookings recorded for this trip yet.', left, curY + 12, { width: inner, align: 'center' });
    curY += 36;
  }

  // --- Totals Summary Bar ---
  const pendingCount = bookedCount - boardedCount - noShowCount;
  const totalCapacity = view.totalSeats ?? 0;
  const vacantCount = totalCapacity > 0 ? Math.max(0, totalCapacity - bookedCount) : 0;

  const summaryH = 26;
  if (curY + summaryH + 10 > house.bottom) {
    house.newPage();
    curY = house.y;
  } else {
    curY += 10;
  }

  doc.save().roundedRect(left, curY, inner, summaryH, 4).lineWidth(0.8).fillAndStroke(SOFT, LINE).restore();

  const summaryParts: string[] = [
    `Total Booked: ${bookedCount}`,
    `Boarded: ${boardedCount}`,
    `No-show: ${noShowCount}`,
    `Pending: ${pendingCount}`,
  ];
  if (totalCapacity > 0) {
    summaryParts.push(`Bus Capacity: ${totalCapacity}`);
    summaryParts.push(`Vacant Seats: ${vacantCount}`);
  }

  const summaryText = summaryParts.join('   |   ');
  doc.font(fonts.bold).fontSize(9).fillColor(INK).text(summaryText, left + 12, curY + 8, { width: inner - 24, align: 'center', lineBreak: false });

  // --- Footer on all pages (company line, generated time in IST, page X of Y)
  return house.finish();
}
