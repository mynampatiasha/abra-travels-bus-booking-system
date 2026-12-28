import {
  defaultSeatMap,
  parseSeatMapToSeats,
} from '../buses_client_manage.service';

describe('SeatLayoutBuilder', () => {
  describe('defaultSeatMap', () => {
    it('generates 4-seat rows for 2+2 Seater', () => {
      const { map, decks } = defaultSeatMap('2+2 Seater', 40);
      expect(decks).toBe(1);
      expect(map.length).toBe(10);
      expect(map[0]).toBe('SS_SS');
    });

    it('starts a sleeper bus with berths on two decks', () => {
      const drawn = defaultSeatMap('2+1 Sleeper', 30);
      expect(drawn).toEqual({
        decks: 2,
        map: Array(5).fill('BB_B'),
        upperDeckMap: Array(5).fill('BB_B'),
      });
    });

    it('draws a bus with seats below and berths above', () => {
      for (const capacity of [2, 7, 8, 30, 36, 45]) {
        const drawn = defaultSeatMap('Seater + Sleeper', capacity);
        expect(drawn.decks).toBe(2);
        expect(drawn.map.join('')).not.toContain('B');
        expect(drawn.upperDeckMap!.join('')).not.toContain('S');
        expect(parseSeatMapToSeats(drawn.map, drawn.upperDeckMap).totalSeats).toBe(capacity);
      }
    });

    it('never makes more berths than the bus has', () => {
      for (const capacity of [1, 3, 4, 31, 32, 36, 40]) {
        const drawn = defaultSeatMap('2+1 Sleeper', capacity);
        expect(parseSeatMapToSeats(drawn.map, drawn.upperDeckMap).totalSeats).toBe(capacity);
      }
    });
  });

  describe('parseSeatMapToSeats', () => {
    it('parses single deck seater map correctly', () => {
      const lower = ['SS_SS', 'SL_SS'];
      const parsed = parseSeatMapToSeats(lower);

      expect(parsed.totalSeats).toBe(8);
      expect(parsed.ladiesSeatsCount).toBe(1);
      expect(parsed.berthCount).toBe(0);

      // Check ladies seat
      const ladiesSeat = parsed.seats.find((s) => s.isLadies);
      expect(ladiesSeat).toBeDefined();
      expect(ladiesSeat?.seatNumber).toBe('6');
      expect(ladiesSeat?.row).toBe(1);
      expect(ladiesSeat?.col).toBe(1);
    });

    it('parses double deck layout with sleeper berths correctly', () => {
      const lower = ['BB_B', 'BB_B'];
      const upper = ['BB_B', 'BB_B'];
      const parsed = parseSeatMapToSeats(lower, upper);

      expect(parsed.totalSeats).toBe(12);
      expect(parsed.berthCount).toBe(12);

      // First lower berth
      expect(parsed.seats[0]?.seatNumber).toBe('L1');
      expect(parsed.seats[0]?.deck).toBe(1);
      expect(parsed.seats[0]?.type).toBe('SLEEPER');
      expect(parsed.seats[0]?.category).toBe('PREMIUM');

      // First upper berth
      const firstUpper = parsed.seats.find((s) => s.deck === 2);
      expect(firstUpper?.seatNumber).toBe('U1');
      expect(firstUpper?.type).toBe('SLEEPER');
    });
  });
});
