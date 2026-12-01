import { Router } from 'express';
import { env } from '../config/env.js';

const router = Router();
const cache = new Map<string, { expiresAt: number; payload: unknown }>();
type GeomagneticSnapshot = {
  kp: number;
  aIndex: number | null;
  stationCount: number | null;
  observedAt: string | null;
  source: string;
};
let lastGeomagnetic: GeomagneticSnapshot | null = null;

function coordinate(value: unknown, min: number, max: number) {
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed >= min && parsed <= max ? parsed : null;
}

async function googleWeather(path: string, latitude: number, longitude: number) {
  const query = new URLSearchParams({
    key: env.googleWeatherApiKey,
    'location.latitude': String(latitude),
    'location.longitude': String(longitude),
    unitsSystem: 'METRIC',
    languageCode: 'es',
  });
  if (path.includes('/hours:')) query.set('hours', '8');
  const response = await fetch(`https://weather.googleapis.com/v1/${path}?${query}`, {
    signal: AbortSignal.timeout(10_000),
  });
  const payload = await response.json();
  if (!response.ok) {
    const message = (payload as any)?.error?.message || 'Weather API no respondió correctamente';
    throw new Error(message);
  }
  return payload;
}

async function spaceWeather() {
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      const response = await fetch(
        'https://services.swpc.noaa.gov/products/noaa-planetary-k-index.json',
        { signal: AbortSignal.timeout(8_000) },
      );
      if (!response.ok) throw new Error('NOAA no disponible');
      const records = await response.json() as unknown[];
      const latest = records.at(-1);
      let time: unknown;
      let kpValue: unknown;
      let aValue: unknown;
      let stationsValue: unknown;
      if (Array.isArray(latest)) {
        const headers = Array.isArray(records[0]) ? records[0].map(String) : [];
        const field = (name: string) => latest[headers.indexOf(name)];
        time = field('time_tag');
        kpValue = field('Kp');
        aValue = field('a_running');
        stationsValue = field('station_count');
      } else if (latest && typeof latest === 'object') {
        const row = latest as Record<string, unknown>;
        time = row.time_tag;
        kpValue = row.Kp ?? row.kp;
        aValue = row.a_running;
        stationsValue = row.station_count;
      }
      const kp = Number(kpValue);
      if (!Number.isFinite(kp)) throw new Error('Dato Kp inválido');
      const aIndex = Number(aValue);
      const stationCount = Number(stationsValue);
      lastGeomagnetic = {
        kp,
        aIndex: Number.isFinite(aIndex) ? aIndex : null,
        stationCount: Number.isFinite(stationCount) ? stationCount : null,
        observedAt: time ? String(time) : null,
        source: 'NOAA SWPC',
      };
      return lastGeomagnetic;
    } catch {
      if (attempt == 0) {
        await new Promise((resolve) => setTimeout(resolve, 250));
      }
    }
  }
  return lastGeomagnetic;
}

async function locationName(latitude: number, longitude: number) {
  try {
    const query = new URLSearchParams({
      latlng: `${latitude},${longitude}`,
      key: env.googleWeatherApiKey,
      language: 'es',
    });
    const result = await fetch(
      `https://maps.googleapis.com/maps/api/geocode/json?${query}`,
      { signal: AbortSignal.timeout(8_000) },
    );
    if (!result.ok) return null;
    const payload = (await result.json()) as {
      status?: string;
      results?: Array<{
        address_components?: Array<{
          long_name?: string;
          types?: string[];
        }>;
      }>;
    };
    if (payload.status !== 'OK') return null;
    const components = payload.results?.flatMap(
      (item) => item.address_components ?? [],
    ) ?? [];
    const preferredTypes = [
      'locality',
      'administrative_area_level_2',
      'sublocality',
      'administrative_area_level_1',
    ];
    for (const type of preferredTypes) {
      const match = components.find((item) => item.types?.includes(type));
      if (match?.long_name) return match.long_name;
    }
    return null;
  } catch {
    return null;
  }
}

router.get('/', async (request, response, next) => {
  try {
    const latitude = coordinate(request.query.latitude, -90, 90);
    const longitude = coordinate(request.query.longitude, -180, 180);
    if (latitude === null || longitude === null) {
      response.status(400).json({ message: 'Coordenadas inválidas.' });
      return;
    }
    if (!env.googleWeatherApiKey) {
      response.status(503).json({ message: 'Weather API aún no está configurada.' });
      return;
    }
    const cacheKey = `${latitude.toFixed(3)},${longitude.toFixed(3)}`;
    const cached = cache.get(cacheKey);
    if (cached && cached.expiresAt > Date.now()) {
      response.json(cached.payload);
      return;
    }
    const [current, hourly, geomagnetic, locationLabel] = await Promise.all([
      googleWeather('currentConditions:lookup', latitude, longitude),
      googleWeather('forecast/hours:lookup', latitude, longitude),
      spaceWeather(),
      locationName(latitude, longitude),
    ]);
    const payload = {
      current,
      hourly,
      geomagnetic,
      locationLabel,
      fetchedAt: new Date().toISOString(),
    };
    cache.set(cacheKey, {
      expiresAt: Date.now() + (geomagnetic ? 5 * 60_000 : 20_000),
      payload,
    });
    response.json(payload);
  } catch (error) {
    next(error);
  }
});

export const weatherRouter = router;
