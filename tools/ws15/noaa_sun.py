import math, datetime as dt, sys

def jd(d):
    y, m = d.year, d.month
    day = d.day + (d.hour + d.minute / 60 + d.second / 3600) / 24
    if m <= 2:
        y -= 1; m += 12
    a = y // 100; b = 2 - a + a // 4
    return int(365.25 * (y + 4716)) + int(30.6001 * (m + 1)) + day + b - 1524.5

def sun_elev(t_utc, lat, lon):
    JD = jd(t_utc)
    T = (JD - 2451545) / 36525
    L0 = (280.46646 + T * (36000.76983 + T * 0.0003032)) % 360
    M = 357.52911 + T * (35999.05029 - 0.0001537 * T)
    e = 0.016708634 - T * (0.000042037 + 0.0000001267 * T)
    r = math.radians
    C = (math.sin(r(M)) * (1.914602 - T * (0.004817 + 0.000014 * T))
         + math.sin(r(2 * M)) * (0.019993 - 0.000101 * T) + math.sin(r(3 * M)) * 0.000289)
    true_long = L0 + C
    omega = 125.04 - 1934.136 * T
    app = true_long - 0.00569 - 0.00478 * math.sin(r(omega))
    eps0 = 23 + (26 + (21.448 - T * (46.815 + T * (0.00059 - T * 0.001813))) / 60) / 60
    eps = eps0 + 0.00256 * math.cos(r(omega))
    decl = math.degrees(math.asin(math.sin(r(eps)) * math.sin(r(app))))
    y = math.tan(r(eps / 2)) ** 2
    eqt = 4 * math.degrees(y * math.sin(2 * r(L0)) - 2 * e * math.sin(r(M)) + 4 * e * y * math.sin(r(M)) * math.cos(2 * r(L0))
                           - 0.5 * y * y * math.sin(4 * r(L0)) - 1.25 * e * e * math.sin(2 * r(M)))
    minutes = t_utc.hour * 60 + t_utc.minute + t_utc.second / 60
    tst = (minutes + eqt + 4 * lon) % 1440
    ha = tst / 4 - 180
    if ha < -180: ha += 360
    cosz = math.sin(r(lat)) * math.sin(r(decl)) + math.cos(r(lat)) * math.cos(r(decl)) * math.cos(r(ha))
    return 90 - math.degrees(math.acos(max(-1, min(1, cosz))))

def events(day, lat, lon):
    start = dt.datetime(day.year, day.month, day.day, tzinfo=dt.timezone.utc) - dt.timedelta(hours=lon / 15)
    prev = None; rise = sets = None
    for k in range(0, 24 * 60 + 1):
        t = start + dt.timedelta(minutes=k)
        v = sun_elev(t.replace(tzinfo=None), lat, lon) + 0.833
        if prev is not None:
            if prev < 0 <= v and rise is None: rise = t
            if prev >= 0 > v and sets is None: sets = t
        prev = v
    return rise, sets

for name, lat, lon, day in [("littlerock-jun", 34.7465, -92.2896, dt.date(2026, 6, 21)), ("littlerock-dec", 34.7465, -92.2896, dt.date(2026, 12, 21)), ("fairbanks-jun", 64.8378, -147.7164, dt.date(2026, 6, 21)), ("longyearbyen-jun", 78.22, 15.65, dt.date(2026, 6, 21)), ("longyearbyen-dec", 78.22, 15.65, dt.date(2026, 12, 21)), ("sydney-dec", -33.8688, 151.2093, dt.date(2026, 12, 21))]:
    r_, s_ = events(day, lat, lon)
    print(name, r_.timestamp() if r_ else None, s_.timestamp() if s_ else None, r_, s_)
