-- ###############               INFORMACJE O BAZIE DANYCH               ###############
use finance_db;

SELECT * FROM assets;
SELECT * FROM daily_quotes
ORDER BY quote_date DESC;
SELECT * FROM financial_reports;
SELECT * FROM valuation_ratios;

-- STRUKTURA CALEJ BAZY DANYCH
SELECT 
    TABLE_NAME AS nazwa_tabeli,
    COLUMN_NAME AS nazwa_kolumny,
    DATA_TYPE AS typ_danych,
    CHARACTER_MAXIMUM_LENGTH AS max_dlugosc,
    IS_NULLABLE AS czy_puste
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = DATABASE() 
ORDER BY TABLE_NAME, ORDINAL_POSITION;

-- #################################################################################

-- NAJWYŻSZA ZMIENNOŚĆ DZIENNA WŚRÓD PAR WALUTOWYCH (FOREX) W CIĄGU 30 DNI
SELECT a.symbol, a.name, a.currency,  
	   ROUND(AVG(((dq.high_price - dq.low_price) / dq.close_price) * 100), 2) AS sr_zmiennosc_cenowa FROM assets a
JOIN daily_quotes dq ON a.asset_id = dq.asset_id 
WHERE 
	asset_type = 'FOREX' 
	AND is_active = 1 
	AND quote_date > CURRENT_DATE() - INTERVAL 30 DAY 
GROUP BY symbol, name, currency
ORDER BY sr_zmiennosc_cenowa DESC;

-- ŚREDNI KURSY DLA GLÓWNYCH PAR Z USD
SELECT a.name,
	   YEAR(q.quote_date) AS rok, MONTH(q.quote_date) AS miesiac, 
	   AVG(q.close_price) AS srednia_zamkniecia
FROM assets a
JOIN daily_quotes q ON a.asset_id = q.asset_id
WHERE asset_type = 'FOREX' AND a.name LIKE '%USD%'
GROUP BY a.name, YEAR(q.quote_date), MONTH(q.quote_date)
ORDER BY name, YEAR(q.quote_date), MONTH(q.quote_date);

-- WALUTY ZE STOPĄ ZWROTU POWYŻEJ ŚREDNIEJ DLA CAŁEGO RYNKU FOREX
WITH skrajne_ceny AS (
	SELECT a.asset_id, a.name,
	   FIRST_VALUE(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC) AS najstarsza_cena,
	   LAST_VALUE(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC 
			ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS najnowsza_cena
	FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id 
	WHERE a.asset_type = 'FOREX' AND q.quote_date > CURRENT_DATE() - INTERVAL 180 DAY
), stopy_zwrotu AS (
	SELECT DISTINCT name,
		   ROUND((najnowsza_cena - najstarsza_cena) / najstarsza_cena * 100, 3) AS calkowita_stopa_zwrotu_procent
    FROM skrajne_ceny
), srednia_rynku AS (
    SELECT AVG(calkowita_stopa_zwrotu_procent) AS srednia_stopa_zwrotu
    FROM stopy_zwrotu
)

SELECT 
    sz.name, sz.calkowita_stopa_zwrotu_procent
FROM stopy_zwrotu sz
CROSS JOIN srednia_rynku sr
WHERE sz.calkowita_stopa_zwrotu_procent > sr.srednia_stopa_zwrotu
ORDER BY sz.calkowita_stopa_zwrotu_procent DESC;

-- KORELACJA ZMIAN DZIENNYCH MIĘDZY PARĄ WALUTOWĄ (EUR/USD) A INDEKSEM GIEŁDOWYM S&P 500 (^GSPC)
WITH skrajne_ceny AS (
		SELECT a.asset_id, a.symbol, q.adj_close, q.quote_date,
		   LAG(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) AS poprzedni_adj_close
		FROM daily_quotes q
		JOIN assets a ON a.asset_id = q.asset_id 
		WHERE (a.symbol = '^GSPC' OR a.symbol = 'EURUSD=X')
			AND q.quote_date > CURRENT_DATE() - INTERVAL 180 DAY
), stopa_zwrotu_sp500 AS (
		SELECT  quote_date,
			(adj_close - poprzedni_adj_close) / poprzedni_adj_close AS dzienna_stopa_zwrotu_sp500
		FROM skrajne_ceny
), stopy_zwrotu_eur_dol AS (
		SELECT  quote_date,
		(adj_close - poprzedni_adj_close) / poprzedni_adj_close AS dzienna_stopa_zwrotu_eur_dol
		FROM skrajne_ceny
		WHERE symbol = 'EURUSD=X'
)

SELECT 
    (COUNT(*) * SUM(sz_ed.dzienna_stopa_zwrotu_eur_dol * szs.dzienna_stopa_zwrotu_sp500) 
	- SUM(sz_ed.dzienna_stopa_zwrotu_eur_dol) * SUM(szs.dzienna_stopa_zwrotu_sp500)) / 
    SQRT((COUNT(*) * SUM(POW(sz_ed.dzienna_stopa_zwrotu_eur_dol, 2)) 
	- POW(SUM(sz_ed.dzienna_stopa_zwrotu_eur_dol), 2)) * (COUNT(*) * 
    SUM(POW(szs.dzienna_stopa_zwrotu_sp500, 2)) - POW(SUM(szs.dzienna_stopa_zwrotu_sp500), 2))) 
		AS korelacja_eurusd_sp500
FROM stopy_zwrotu_eur_dol sz_ed
JOIN stopa_zwrotu_sp500 szs ON sz_ed.quote_date = szs.quote_date;

-- OBLICZ 6-MIESIĘCZNĄ PROCENTOWĄ STOPĘ ZWROTU DLA FUNDUSZY ETF, 
-- PORÓWNUJĄC SKORYGOWANĄ CENĘ ZAMKNIĘCIA Z PIERWSZEGO I OSTATNIEGO DNIA OSTATNICH 180 DNI
WITH skrajne_ceny AS (
	SELECT a.asset_id, a.name,
	   FIRST_VALUE(adj_close) OVER (PARTITION BY asset_id ORDER BY quote_date ASC) AS najstarsza_cena,
	   LAST_VALUE(adj_close) OVER (PARTITION BY asset_id ORDER BY quote_date ASC 
			ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS najnowsza_cena
	FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id 
	WHERE a.asset_type = 'ETF' AND q.quote_date > CURRENT_DATE() - INTERVAL 180 DAY
)

SELECT DISTINCT name, ROUND((najnowsza_cena - najstarsza_cena) / najstarsza_cena * 100, 3) AS calkowita_stopa_zwrotu_procent  
FROM skrajne_ceny
ORDER BY calkowita_stopa_zwrotu_procent DESC;

-- PODAJ SUME, MAKSIMUM I DZIENNĄ ŚREDNIĄ WOLUMENU ORAZ WARTOŚCI OBROTU DLA FUNDUSZY ETF Z OSTATNICH 30 DNI
SELECT a.name, SUM(q.volume) AS suma_wolumenu, 
	   MAX(q.volume) AS najwiekszy_wolumen_sesja,
	   AVG(q.volume) AS sredni_dzienny_wolumen,
       ROUND(AVG(q.volume * q.close_price), 2) AS srednia_wartosc_obrotu
FROM daily_quotes q
JOIN assets a ON a.asset_id = q.asset_id 
WHERE a.asset_type = 'ETF' AND q.quote_date > CURRENT_DATE() - INTERVAL 30 DAY
GROUP BY a.asset_id, a.name
ORDER BY srednia_wartosc_obrotu DESC;

-- ZBUDUJ ZESTAWIENIE STÓP ZWROTU DLA ETF DLA OSTATNIEJ SESJI W HORYZONTACH 1 DNIA, 1 TYGODNIA, 1 MIESIĄCA ORAZ 6 MIESIĘCY
WITH wyliczenie_sesji AS (
	SELECT a.name, q.quote_date, q.adj_close AS cena_skorygowana,
		ROUND((q.adj_close / LAG(q.adj_close, 1) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_1d_proc,
		ROUND((q.adj_close / LAG(q.adj_close, 5) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_1t_proc,
		ROUND((q.adj_close / LAG(q.adj_close, 21) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_1m_proc,
		ROUND((q.adj_close / LAG(q.adj_close, 126) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_6m_proc,
        DENSE_RANK() OVER (ORDER BY q.quote_date DESC) AS najnowsze_sesje
	FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id 
	WHERE a.asset_type = 'ETF' AND q.quote_date > CURRENT_DATE() - INTERVAL 185 DAY
)

SELECT name, cena_skorygowana, zwrot_1d_proc, zwrot_1t_proc, zwrot_1m_proc, zwrot_6m_proc
FROM wyliczenie_sesji
WHERE najnowsze_sesje = 1 
ORDER BY zwrot_6m_proc DESC;

-- WYGENERUJ RANKING KWARTYLOWY FUNDUSZY ETF WEDŁUG WSKAŹNIKA SHARPE'A ZA OSTATnie 12 MIESIĘCY
WITH dzienne_stopy AS (
	SELECT q.asset_id, a.name, q.quote_date,
		   ROUND((q.adj_close / LAG(q.adj_close, 1) OVER(PARTITION BY q.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS dzienny_zwrot_proc
	FROM daily_quotes q
	JOIN assets a ON a.asset_id = q.asset_id
	WHERE a.asset_type = 'ETF' AND q.quote_date > CURRENT_DATE() - INTERVAL 365 DAY
), statystyki_etf AS (
	SELECT asset_id, name, AVG(dzienny_zwrot_proc) AS dzienny_sredni_zwrot,
		   STDDEV_SAMP(dzienny_zwrot_proc) AS zmiennosc_zwrotu,
		   AVG(dzienny_zwrot_proc) / STDDEV_SAMP(dzienny_zwrot_proc) AS wskaznik_sharpea
	FROM dzienne_stopy
	GROUP BY asset_id, name
), kwartyle_etf AS (
	SELECT name, dzienny_sredni_zwrot,
		   NTILE(4) OVER (ORDER BY wskaznik_sharpea DESC) AS kwartyle_sharpea
	FROM statystyki_etf
    ORDER BY kwartyle_sharpea ASC, wskaznik_sharpea DESC
)

SELECT name, dzienny_sredni_zwrot,
	CASE
		WHEN kwartyle_sharpea = 1 THEN 'Wysoka Efektywność'
        WHEN kwartyle_sharpea = 2 THEN 'Stabilni'
        WHEN kwartyle_sharpea = 3 THEN 'Wymagający Korekty'
        WHEN kwartyle_sharpea = 4 THEN 'Słabe Aktywa'
	END AS jakosc_zwrotu
FROM kwartyle_etf;

-- -- WYKRYWANIE ANOMALII WOLUMENU (VOLUME SPIKES > 3 SIGMA) POŁĄCZONYCH ZE ZMIANĄ CENY DLA DANEJ GRUPY ETF-ÓW
WITH statystyki_etf AS (
    SELECT 
        q.asset_id, a.name AS nazwa, q.quote_date AS data, q.volume,
        AVG(q.volume) OVER (PARTITION BY q.asset_id) AS srednia_wolumenu,
        STDDEV_SAMP(q.volume) OVER (PARTITION BY q.asset_id) AS odchylenie_wolumenu
    FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'ETF' 
      AND q.quote_date > CURRENT_DATE() - INTERVAL 365 DAY
)
SELECT nazwa, data, volume AS wolumen,
    ROUND(volume / srednia_wolumenu, 2) AS wielokrotnosc_sredniej_wolumenu,
    ROUND(((volume - srednia_wolumenu) / srednia_wolumenu) * 100, 2) AS proc_zmiennosc_wolemenu
FROM statystyki_etf
WHERE volume > srednia_wolumenu + (3 * odchylenie_wolumenu)
ORDER BY proc_zmiennosc_wolemenu DESC;

-- ŚREDNIA DZIENNA ZMIENNOŚĆ I STOPĘ ZWROTU DLA SUROWCÓW W OSTATNIM MIESIĄCU
WITH dzienne_stopy AS (
	SELECT a.asset_id, a.name, a.currency, q.quote_date AS data, q.adj_close AS data_zamkniecia,
		   ROUND((q.adj_close / LAG(q.adj_close, 1) OVER(PARTITION BY a.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_1d_proc
	FROM assets a
	JOIN daily_quotes q ON a.asset_id = q.asset_id
	WHERE asset_type = 'COMMODITY'
		AND q.quote_date > CURRENT_DATE() - INTERVAL 1 MONTH
)

SELECT name,
	   AVG(zwrot_1d_proc) AS dzienny_sredni_zwrot,
	   ROUND(STDDEV_SAMP(zwrot_1d_proc), 3) AS zmiennosc_zwrotu
FROM dzienne_stopy
GROUP BY name;

-- SUROWCE Z NAJWYZSZA STOPA ZWROTU W UJECIU ROK DO ROKU
WITH roczne_notowania AS (
    SELECT a.asset_id, a.name, q.quote_date, q.adj_close,
        ROW_NUMBER() OVER (PARTITION BY a.asset_id ORDER BY q.quote_date ASC) AS najstarsza_sesja,
        ROW_NUMBER() OVER (PARTITION BY a.asset_id ORDER BY q.quote_date DESC) AS najnowsza_sesja
    FROM assets a
    JOIN daily_quotes q ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'COMMODITY'
      AND q.quote_date >= CURRENT_DATE() - INTERVAL 1 YEAR
      AND q.adj_close > 0
), granice_cenowe AS (
    SELECT name,
        MAX(CASE WHEN najstarsza_sesja = 1 THEN adj_close END) AS cena_pocz,
        MAX(CASE WHEN najnowsza_sesja = 1 THEN adj_close END) AS cena_kon
    FROM roczne_notowania
    GROUP BY asset_id, name
)
SELECT name AS surowiec,
    ROUND(cena_pocz, 2) AS cena_poczatkowa,
    ROUND(cena_kon, 2) AS cena_koncowa,
    ROUND(((cena_kon / cena_pocz) - 1) * 100, 2) AS roczny_zwrot_proc
FROM granice_cenowe
WHERE cena_pocz IS NOT NULL AND cena_pocz > 0
ORDER BY roczny_zwrot_proc DESC;

-- IDENTYFIKACJA DNI Z ANOMALIA WOLUMENU DLA ROPY NAFTOWEJ I ZLOTA
WITH statystyki AS (
    SELECT 
        q.asset_id, a.name AS nazwa, q.quote_date AS data, q.volume,
        AVG(q.volume) OVER (PARTITION BY q.asset_id) AS srednia_wolumenu,
        STDDEV_SAMP(q.volume) OVER (PARTITION BY q.asset_id) AS odchylenie_wolumenu
    FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'COMMODITY' AND (a.name LIKE '%GOLD%' OR a.name LIKE '%OIL%') 
)
SELECT nazwa, data, volume AS wolumen,
    ROUND(volume / srednia_wolumenu, 2) AS wielokrotnosc_sredniej_wolumenu,
    ROUND(((volume - srednia_wolumenu) / srednia_wolumenu) * 100, 2) AS proc_zmiennosc_wolemenu
FROM statystyki
WHERE volume > srednia_wolumenu + (3 * odchylenie_wolumenu)
ORDER BY proc_zmiennosc_wolemenu DESC;

-- KORELACJA ZMIAN CEN ZLOTA ZE ZMIANAMI KURSU DOLARA (USD)
WITH bazowe_dane AS (
		SELECT a.asset_id, q.quote_date, q.adj_close,
			LAG(q.adj_close) OVER (PARTITION BY a.asset_id ORDER BY q.quote_date) AS poprzedni_adj_close
		FROM daily_quotes q
		JOIN assets a ON a.asset_id = q.asset_id 
		WHERE (a.asset_id = 899 OR a.asset_id = 884)
			AND q.quote_date >= CURRENT_DATE() - INTERVAL 185 DAY
),	dzienne_stopy AS (
		SELECT asset_id, quote_date, 
			(adj_close - poprzedni_adj_close) / poprzedni_adj_close AS dzienna_stopa_zwrotu
		FROM bazowe_dane
		WHERE poprzedni_adj_close IS NOT NULL
		  AND quote_date > CURRENT_DATE() - INTERVAL 180 DAY
),	zloto_zwrot AS (
		SELECT asset_id, quote_date, dzienna_stopa_zwrotu AS zwrot_zloto
		FROM dzienne_stopy
		WHERE asset_id = 899
),	dolar_zwrot AS (
		SELECT asset_id, quote_date, dzienna_stopa_zwrotu AS zwrot_dolar
		FROM dzienne_stopy
		WHERE asset_id = 884
)

SELECT (COUNT(*) * SUM(d.zwrot_dolar * z.zwrot_zloto) - SUM(d.zwrot_dolar) * SUM(z.zwrot_zloto)) /  
    SQRT((COUNT(*) * SUM(POW(d.zwrot_dolar, 2)) - POW(SUM(d.zwrot_dolar), 2)) * 
        (COUNT(*) * SUM(POW(z.zwrot_zloto, 2)) - POW(SUM(z.zwrot_zloto), 2))) AS korelacja_zloto_dolar
FROM dolar_zwrot d
JOIN zloto_zwrot z ON d.quote_date = z.quote_date;

-- NAJWIEKSZE OBSUNIECIE CEN ORAZ CZAS TRWANIA SPADKU DLA RYNKU MIEDZI
WITH ceny_dzien AS (
	SELECT a.asset_id, a.name, q.quote_date, q.adj_close,    
		MAX(q.adj_close) OVER (PARTITION BY a.asset_id ORDER BY q.quote_date ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS najwyzsza_cena
	FROM daily_quotes q
	JOIN assets a ON a.asset_id = q.asset_id 
	WHERE asset_type = 'COMMODITY' AND symbol = 'HG=F'
), flagi_nowych_szczytow AS (
	SELECT asset_id, name, quote_date, adj_close, najwyzsza_cena,
		(adj_close / najwyzsza_cena - 1) * 100 AS obsuniecie_proc,
        CASE WHEN adj_close = najwyzsza_cena THEN 1 ELSE 0 END AS czy_nowy_szczyt
	FROM ceny_dzien
), grupy_spadkowe AS (
	SELECT asset_id, name, quote_date, obsuniecie_proc,
		   SUM(czy_nowy_szczyt) OVER (PARTITION BY asset_id ORDER BY quote_date ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS id_fali
	FROM flagi_nowych_szczytow
), statystyki_fal AS (
    SELECT name, id_fali,
		   MIN(obsuniecie_proc) AS max_obsuniecie_w_fali,
		   COUNT(*) AS czas_trwania_dni
    FROM grupy_spadkowe
    GROUP BY name, id_fali
)

SELECT name AS surowiec,
    ROUND(MIN(max_obsuniecie_w_fali), 2) AS max_obsuniecie_proc,
    MAX(czas_trwania_dni) AS max_czas_trwania_dni
FROM statystyki_fal
GROUP BY name;

-- SREDNIA DZIENNA ZMIENNOSC DLA 10 KRYPTOWALUT W OSTATNICH 30 DNIACH
WITH dzienne_stopy AS (
	SELECT a.asset_id, a.name, a.currency, a.market_cap, q.quote_date AS data, q.adj_close AS data_zamkniecia,
		   ROUND((q.adj_close / LAG(q.adj_close, 1) OVER(PARTITION BY a.asset_id ORDER BY q.quote_date) - 1) * 100, 2) AS zwrot_1d_proc
	FROM assets a
	JOIN daily_quotes q ON a.asset_id = q.asset_id
	WHERE asset_type = 'CRYPTO'
		AND q.quote_date > CURRENT_DATE() - INTERVAL 31 DAY
)

SELECT name,
	   AVG(zwrot_1d_proc) AS dzienny_sredni_zwrot,
	   ROUND(STDDEV_SAMP(zwrot_1d_proc), 3) AS zmiennosc_zwrotu
FROM dzienne_stopy
GROUP BY name 
ORDER BY dzienny_sredni_zwrot DESC LIMIT 10;

-- IDENTYFIKACJA DNI Z ANOMALIA WOLUMENU DLA BITCOINA (BTC-USD)
WITH statystyki AS (
    SELECT 
        q.asset_id, a.name AS nazwa, q.quote_date AS data, q.volume,
        AVG(q.volume) OVER (PARTITION BY q.asset_id) AS srednia_wolumenu,
        STDDEV_SAMP(q.volume) OVER (PARTITION BY q.asset_id) AS odchylenie_wolumenu
    FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'CRYPTO' AND (a.symbol = 'BTC-USD') 
)
SELECT nazwa, data, volume AS wolumen,
    ROUND(volume / srednia_wolumenu, 2) AS wielokrotnosc_sredniej_wolumenu,
    ROUND(((volume - srednia_wolumenu) / srednia_wolumenu) * 100, 2) AS proc_zmiennosc_wolemenu
FROM statystyki
WHERE volume > srednia_wolumenu + (3 * odchylenie_wolumenu)
ORDER BY proc_zmiennosc_wolemenu DESC;

-- MNAJWIEKSZE OBSUNIECIE CEN ORAZ CZAS TRWANIA SPADKU BITCOINA
WITH ceny_dzien AS (
	SELECT a.asset_id, a.name, q.quote_date, q.adj_close,    
		MAX(q.adj_close) OVER (PARTITION BY a.asset_id ORDER BY q.quote_date ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS najwyzsza_cena
	FROM daily_quotes q
	JOIN assets a ON a.asset_id = q.asset_id 
	WHERE asset_type = 'CRYPTO' AND symbol = 'BTC-USD'
), flagi_nowych_szczytow AS (
	SELECT asset_id, name, quote_date, adj_close, najwyzsza_cena,
		(adj_close / najwyzsza_cena - 1) * 100 AS obsuniecie_proc,
        CASE WHEN adj_close = najwyzsza_cena THEN 1 ELSE 0 END AS czy_nowy_szczyt
	FROM ceny_dzien
), grupy_spadkowe AS (
	SELECT asset_id, name, quote_date, obsuniecie_proc,
		   SUM(czy_nowy_szczyt) OVER (PARTITION BY asset_id ORDER BY quote_date ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS id_fali
	FROM flagi_nowych_szczytow
), statystyki_fal AS (
    SELECT name, id_fali,
		   MIN(obsuniecie_proc) AS max_obsuniecie_w_fali,
		   COUNT(*) AS czas_trwania_dni
    FROM grupy_spadkowe
    GROUP BY name, id_fali
)

SELECT name AS surowiec,
    ROUND(MIN(max_obsuniecie_w_fali), 2) AS max_obsuniecie_proc,
    MAX(czas_trwania_dni) AS max_czas_trwania_dni
FROM statystyki_fal
GROUP BY name;

-- KORELACJA ZMIAN DZIENNYCH BITCOINA (BTC-USD) ZE ZMIANAMI INDEKSU S&P 500 (^GSPC)
WITH skrajne_ceny AS (
		SELECT a.asset_id, a.symbol, q.adj_close, q.quote_date,
		   LAG(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date) AS poprzedni_adj_close
		FROM daily_quotes q
		JOIN assets a ON a.asset_id = q.asset_id 
		WHERE (a.symbol = '^GSPC' OR a.symbol = 'BTC-USD')
			AND q.quote_date > CURRENT_DATE() - INTERVAL 180 DAY
), stopa_zwrotu_sp500 AS (
		SELECT  quote_date,
			(adj_close - poprzedni_adj_close) / poprzedni_adj_close AS dzienna_stopa_zwrotu_sp500
		FROM skrajne_ceny
), stopy_zwrotu_bitcoin AS (
		SELECT  quote_date,
		(adj_close - poprzedni_adj_close) / poprzedni_adj_close AS dzienna_stopa_zwrotu_bitcoin
		FROM skrajne_ceny
		WHERE symbol = 'BTC-USD'
)

SELECT 
    (COUNT(*) * SUM(szb.dzienna_stopa_zwrotu_bitcoin * szs.dzienna_stopa_zwrotu_sp500) 
	- SUM(szb.dzienna_stopa_zwrotu_bitcoin) * SUM(szs.dzienna_stopa_zwrotu_sp500)) / 
    SQRT((COUNT(*) * SUM(POW(szb.dzienna_stopa_zwrotu_bitcoin, 2)) 
	- POW(SUM(szb.dzienna_stopa_zwrotu_bitcoin), 2)) * (COUNT(*) * 
    SUM(POW(szs.dzienna_stopa_zwrotu_sp500, 2)) - POW(SUM(szs.dzienna_stopa_zwrotu_sp500), 2))) 
		AS korelacja_btc_sp500
FROM stopy_zwrotu_bitcoin szb
JOIN stopa_zwrotu_sp500 szs ON szb.quote_date = szs.quote_date;

-- NAJDLUZSZA SERIA DNI WZROSTOWYCH DLA ETHEREUM
WITH ceny_poprzednia AS (
    SELECT a.asset_id, a.name, q.quote_date, q.adj_close,    
        LAG(q.adj_close, 1) OVER (PARTITION BY a.asset_id ORDER BY q.quote_date) AS poprzedni_adj_close
    FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id 
    WHERE a.asset_type = 'CRYPTO' AND a.symbol = 'ETH-USD'
), oznaczone_wzrosty AS (
    SELECT name, quote_date, adj_close, poprzedni_adj_close,
        CASE WHEN adj_close > poprzedni_adj_close THEN 1 ELSE 0 END AS czy_wzrost,
        ROW_NUMBER() OVER (ORDER BY quote_date) - 
        ROW_NUMBER() OVER (PARTITION BY CASE WHEN adj_close > poprzedni_adj_close THEN 1 ELSE 0 END ORDER BY quote_date) AS id_serii
    FROM ceny_poprzednia
), dlugosc_serii AS (
    SELECT name,id_serii, COUNT(*) AS liczba_dni_w_serii,
        MIN(quote_date) AS data_startu, MAX(quote_date) AS data_konca
    FROM oznaczone_wzrosty
    WHERE czy_wzrost = 1 
    GROUP BY name, id_serii
)
SELECT name AS kryptowaluta,
    MAX(liczba_dni_w_serii) AS najdluzsza_seria_dni_wzrostowych
FROM dlugosc_serii
GROUP BY name;

-- 10 NAJBARDZIEJ NIEDOWARTOŚCIOWANYCH SPÓŁEK (NISKI P/E + DOBRY PEG)
SELECT 
    a.symbol, a.name, a.sector, vr.current_price, 
    vr.trailing_pe, vr.forward_pe, vr.peg_ratio
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.trailing_pe > 0 
  AND vr.peg_ratio > 0
ORDER BY vr.peg_ratio ASC
LIMIT 10;

-- SPÓŁKI O NAJWYŻSZEJ STOPIE DYWIDENDY Z BEZPIECZNYM PAYOUT RATIO
SELECT 
    a.symbol, a.name, a.sector, 
    vr.dividend_yield * 100 AS proc_stopa_dywidendy, 
    vr.payout_ratio * 100 AS proc_czest_wyplat,
    vr.current_price
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.dividend_yield > 0 
  AND vr.payout_ratio BETWEEN 0.1 AND 0.7
ORDER BY vr.dividend_yield DESC
LIMIT 10;

-- SPÓŁKI Z SEKTORA TECHNOLOGY ZE STOPĄ DYWIDENDY > 2%
SELECT a.symbol, a.name, a.sector, vr.dividend_yield 
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.dividend_yield > 0.02 
  AND a.sector = 'Technology' 
ORDER BY vr.dividend_yield DESC;

-- SPÓŁKI MAKSYMALNIE 5% OD 52-TYGODNIOWEGO DOŁKA
SELECT a.symbol, a.name, vr.current_price, vr.fifty_two_week_low 
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.fifty_two_week_low > 0 
  AND vr.current_price >= vr.fifty_two_week_low 
  AND vr.current_price <= vr.fifty_two_week_low * 1.05;

-- ŚREDNI I MEDIANA P/E DLA KAŻDEGO SEKTORA
WITH podzial_sektor AS (
    SELECT 
        a.sector,
        vr.trailing_pe,
        COUNT(*) OVER (PARTITION BY a.sector) AS ilosc,
        ROW_NUMBER() OVER (PARTITION BY a.sector ORDER BY vr.trailing_pe ASC) AS rank_wzr,
        ROW_NUMBER() OVER (PARTITION BY a.sector ORDER BY vr.trailing_pe DESC) AS rank_mal
    FROM assets a
    JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
    WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
      AND vr.trailing_pe > 0 
      AND a.sector IS NOT NULL 
      AND a.sector != ''
)
SELECT 
    sector,
    COUNT(*) AS ilosc_spolek,
    ROUND(AVG(trailing_pe), 2) AS srednia_pe,
    ROUND(AVG(CASE WHEN rank_wzr IN (rank_mal, rank_mal + 1, rank_mal - 1) THEN trailing_pe END), 2) AS mediana_pe
FROM podzial_sektor
GROUP BY sector
ORDER BY mediana_pe ASC;

-- SPÓŁKI 'TECHNOLOGY' O KAPITALIZACJI WYŻSZEJ NIŻ ŚREDNIA SEKTORA
WITH wartosc_sektor AS (
    SELECT symbol, name, market_cap AS kapitalizacja_rynkowa, 
           AVG(market_cap) OVER(PARTITION BY sector) AS srednia_wartosc_sektora
    FROM assets
    WHERE sector = 'Technology' AND market_cap IS NOT NULL
)
SELECT symbol, name, kapitalizacja_rynkowa, ROUND(srednia_wartosc_sektora, 0) AS srednia_wartosc_sektora
FROM wartosc_sektor
WHERE kapitalizacja_rynkowa > srednia_wartosc_sektora
ORDER BY kapitalizacja_rynkowa DESC;

-- SPÓŁKI PŁACĄCE DYWIDENDĘ > 3% Z PAYOUT RATIO 20%-60%
SELECT a.symbol, a.name, vr.payout_ratio, vr.dividend_yield 
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.dividend_yield > 0.03 
  AND vr.payout_ratio BETWEEN 0.2 AND 0.6
ORDER BY vr.dividend_yield DESC;

-- 5 SPÓŁEK O NAJWIĘKSZEJ MARŻY ZYSKU Z KAPITALIZACJĄ > 50 MLD USD
SELECT a.symbol, a.name, vr.profit_margin, a.market_cap   
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND a.market_cap > 50000000000 
ORDER BY vr.profit_margin DESC 
LIMIT 5;

-- PRZYCHODY I ZYSK NETTO DLA AAPL I GOOGL
SELECT a.symbol, a.name, fis.period_end, fis.line_item, fis.value
FROM assets a
JOIN financial_reports fis ON a.asset_id = fis.asset_id
WHERE a.symbol IN ('AAPL', 'GOOGL') 
  AND fis.statement_type = 'INCOME'
  AND fis.period_type = 'YEAR'
  AND LOWER(fis.line_item) IN ('total revenue', 'net income common stock', 'net income');

-- PRZYCHODY ZA OSTATNI ROK DLA SEKTORA 'TECHNOLOGY'
WITH rank_sektor AS (
    SELECT a.symbol, a.name, a.sector, fis.period_end, fis.line_item, fis.value,
           ROW_NUMBER() OVER(PARTITION BY a.asset_id ORDER BY fis.period_end DESC) AS ranking
    FROM assets a
    JOIN financial_reports fis ON a.asset_id = fis.asset_id
    WHERE fis.statement_type = 'INCOME'
      AND LOWER(fis.line_item) = 'total revenue' 
      AND fis.value IS NOT NULL 
      AND fis.period_type = 'YEAR'
      AND a.sector = 'Technology'
)
SELECT symbol, name, sector, period_end, line_item, value
FROM rank_sektor
WHERE ranking = 1
ORDER BY value DESC;

-- SPÓŁKI Z PEG RATIO < 1.0 I FORWARD PE < TRAILING PE
SELECT a.symbol, a.name, vr.peg_ratio, vr.forward_pe, vr.trailing_pe 
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.peg_ratio > 0 AND vr.peg_ratio < 1.0 
  AND vr.forward_pe > 0 AND vr.trailing_pe > 0 
  AND vr.forward_pe < vr.trailing_pe;

-- SEKTORY ZE ŚREDNIĄ KAPITALIZACJĄ > 100 MLD USD
SELECT 
    sector, 
    COUNT(symbol) AS ilosc_spolek, 
    ROUND(AVG(market_cap) / 1000000000, 2) AS srednia_kapitalizacji_mld
FROM assets
WHERE sector IS NOT NULL AND sector != ''
GROUP BY sector
HAVING AVG(market_cap) > 100000000000
ORDER BY srednia_kapitalizacji_mld DESC;

-- SPÓŁKI, KTÓRYCH DŁUG (TOTAL DEBT) JEST WIĘKSZY NIŻ KAPITALIZACJA
SELECT a.symbol, a.name, a.sector, a.market_cap, vr.total_debt, (vr.total_debt - a.market_cap) AS roznica
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.total_debt > a.market_cap 
  AND vr.total_debt IS NOT NULL 
  AND a.market_cap IS NOT NULL
ORDER BY roznica DESC;

-- SPÓŁKI 'TECHNOLOGY' Z TRAILING PE WYŻSZYM NIŻ ŚREDNIA SEKTORA
WITH sredni_trailingPE_sektor AS (
    SELECT a.symbol, a.sector, vr.trailing_pe, 
           AVG(vr.trailing_pe) OVER (PARTITION BY a.sector) AS sredni_pe_sektora
    FROM assets a
    JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
    WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
      AND a.sector = 'Technology' 
      AND vr.trailing_pe > 0
)
SELECT symbol, sector, trailing_pe, ROUND(sredni_pe_sektora, 2) AS sredni_pe_sektora
FROM sredni_trailingPE_sektor
WHERE trailing_pe > sredni_pe_sektora
ORDER BY trailing_pe DESC;

-- PIVOT BILANSU (GOTÓWKA I DŁUG DŁUGOTERMINOWY) DLA SEKTORA 'TECHNOLOGY'
WITH najnowsze_raporty AS (
    SELECT a.symbol, a.sector, fbs.period_end, fbs.line_item, fbs.value,
           ROW_NUMBER() OVER(PARTITION BY a.asset_id, fbs.line_item ORDER BY fbs.period_end DESC) AS najnowszy_raport
    FROM assets a
    JOIN financial_reports fbs ON a.asset_id = fbs.asset_id
    WHERE a.sector = 'Technology' 
      AND fbs.statement_type = 'BALANCE'
      AND fbs.period_type = 'YEAR'
      AND LOWER(fbs.line_item) IN ('cash and cash equivalents', 'long term debt')
)
SELECT 
    symbol, 
    MAX(period_end) AS okres_sprawozdawczy, 
    SUM(CASE WHEN LOWER(line_item) = 'cash and cash equivalents' THEN value ELSE 0 END) AS suma_pieniedzy,
    SUM(CASE WHEN LOWER(line_item) = 'long term debt' THEN value ELSE 0 END) AS dlugoterminowy_dlug,
    (SUM(CASE WHEN LOWER(line_item) = 'long term debt' THEN value ELSE 0 END) - 
     SUM(CASE WHEN LOWER(line_item) = 'cash and cash equivalents' THEN value ELSE 0 END)) AS net_debt
FROM najnowsze_raporty
WHERE najnowszy_raport = 1
GROUP BY symbol
ORDER BY net_debt DESC;

-- SPÓŁKI Z PRZEPŁYWAMI OPERACYJNYMI > 5 MLD USD
WITH najnowszy_cf AS (
    SELECT a.symbol, a.name, fcf.value AS operating_cash_flow,
           ROW_NUMBER() OVER (PARTITION BY a.asset_id ORDER BY fcf.period_end DESC) AS rn
    FROM assets a
    JOIN financial_reports fcf ON a.asset_id = fcf.asset_id
    WHERE fcf.statement_type = 'CASH_FLOW'
      AND LOWER(fcf.line_item) LIKE '%operating cash flow%'
      AND fcf.period_type = 'YEAR'
)
SELECT symbol, name, operating_cash_flow
FROM najnowszy_cf
WHERE rn = 1 AND operating_cash_flow > 5000000000
ORDER BY operating_cash_flow DESC;

-- 50 SPÓŁEK Z NAJWYŻSZYM FREE CASH FLOW
WITH najnowszy_fcf AS (
    SELECT a.symbol, a.sector, vr.current_price, fcf.value AS free_cash_flow,
           ROW_NUMBER() OVER (PARTITION BY a.asset_id ORDER BY fcf.period_end DESC) AS rn
    FROM assets a
    JOIN valuation_ratios vr ON a.asset_id = vr.asset_id AND vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
    JOIN financial_reports fcf ON a.asset_id = fcf.asset_id
    WHERE fcf.statement_type = 'CASH_FLOW'
      AND LOWER(fcf.line_item) LIKE '%free cash flow%'
      AND fcf.period_type = 'YEAR'
)
SELECT symbol, sector, free_cash_flow, current_price
FROM najnowszy_fcf
WHERE rn = 1 AND free_cash_flow IS NOT NULL
ORDER BY free_cash_flow DESC 
LIMIT 50;

-- RANKING SPÓŁEK OD NAJTAŃSZEJ DO NAJDROŻSZEJ (P/E) W KAŻDYM SEKTORZE
SELECT 
    a.symbol, a.name, a.sector, vr.trailing_pe,
    DENSE_RANK() OVER(PARTITION BY a.sector ORDER BY vr.trailing_pe ASC) AS ranking_najtansza 
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.trailing_pe > 0 
  AND a.sector IS NOT NULL
ORDER BY a.sector, ranking_najtansza ASC;

-- 3 NAJWIĘKSZE SPÓŁKI (POD WZGLĘDEM KAPITAŁU) DLA KAŻDEGO SEKTORA
WITH podzial_sektor AS (
    SELECT symbol, name, sector, market_cap / 1000000000000 AS kapital_bln,
           DENSE_RANK() OVER(PARTITION BY sector ORDER BY market_cap DESC) AS najwiekszy_kapital
    FROM assets
    WHERE sector IS NOT NULL
)
SELECT * 
FROM podzial_sektor
WHERE najwiekszy_kapital <= 3;

-- ŚREDNIA CENA DOCELOWA > 30% I LICZBA REKOMENDACJI > 30 ORAZ PROCENTOWY WZROST WEDŁUG ANALITYKÓW
SELECT a.symbol, a.name, vr.current_price, vr.target_mean_price,
	   ROUND(ABS((vr.target_mean_price - vr.current_price) / vr.current_price ) * 100, 2) AS proc_wzrostu, vr.analyst_count
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
  AND vr.target_mean_price >= vr.current_price * 1.3 
  AND vr.analyst_count > 30
ORDER BY vr.analyst_count DESC;

-- KLASYFIKACJA SPÓŁEK NA 3 KATEGORIE RYZYKA Z LICZBĄ REKOMENDACJI < 30
SELECT a.symbol, a.sector, vr.debt_to_equity, vr.analyst_count,
    CASE 
        WHEN vr.debt_to_equity < 50 THEN 'BEZPIECZNA'
        WHEN vr.debt_to_equity BETWEEN 50 AND 100 THEN 'UMIARKOWANA' 
        ELSE 'RYZYKOWNA'
    END AS profil_ryzyka
 FROM assets a
 JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
 WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios) AND vr.debt_to_equity IS NOT NULL
   AND vr.analyst_count < 30
 ORDER BY vr.debt_to_equity;

-- SPÓŁKI Z ROA 5-KROTNIE WYŻSZYM NIŻ ŚREDNIA DLA SEKTORA
WITH spolka_roa AS (
    SELECT a.symbol, a.name, a.sector,
        (fis.value / fbs.value) AS roa
    FROM assets a
    JOIN financial_reports fis ON a.asset_id = fis.asset_id AND fis.statement_type = 'INCOME'
    JOIN financial_reports fbs ON a.asset_id = fbs.asset_id AND fbs.statement_type = 'BALANCE'
        AND fis.period_end = fbs.period_end 
        AND fis.period_type = fbs.period_type
    WHERE fis.period_type = 'YEAR'
      AND fis.line_item = 'Net Income'
      AND fbs.line_item = 'Total Assets'
      AND a.sector IS NOT NULL
), srednia_roa_sektor AS (
    SELECT sector, 
           AVG(roa) AS sred_roa_sektor
    FROM spolka_roa
    GROUP BY sector
)
SELECT 
    c.symbol, c.name, c.sector, c.roa, s.sred_roa_sektor
FROM spolka_roa c
JOIN srednia_roa_sektor s ON c.sector = s.sector
WHERE c.roa >= 5 * s.sred_roa_sektor
ORDER BY c.roa DESC;

-- SPÓŁKI, KTÓRYCH OPERATING MARGIN > 0.20 I DŁUG STANOWI PONAD 50% PRZYCHODÓW
WITH najnowsze_przychody AS (
    SELECT asset_id, value AS total_revenue,
           ROW_NUMBER() OVER(PARTITION BY asset_id ORDER BY period_end DESC) as rn
    FROM financial_reports
    WHERE statement_type = 'INCOME' 
      AND period_type = 'YEAR' 
      AND LOWER(line_item) = 'total revenue'
)
SELECT a.symbol, a.name, vr.operating_margin, vr.total_debt, np.total_revenue
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id AND vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
JOIN najnowsze_przychody np ON a.asset_id = np.asset_id AND np.rn = 1
WHERE vr.operating_margin > 0.20 
  AND vr.total_debt > (0.50 * np.total_revenue)
ORDER BY vr.operating_margin DESC;


-- OBLICZYĆ ROCZNĄ ZMIANĘ PRZYCHODÓW W DOKŁADNYCH KWOTACH DLA SPÓŁKI 'AAPL' DLA KAŻDEGO ROKU W BAZIE.
SELECT a.asset_id, a.symbol, fr.statement_type, fr.period_type, fr.period_end, fr.line_item, fr.value,
	   fr.value - LAG(fr.value) OVER(PARTITION BY asset_id ORDER BY period_end) AS roznica_poprzedni_rok
FROM financial_reports fr
JOIN assets a ON a.asset_id = fr.asset_id
WHERE a.symbol = 'AAPL' 
	AND fr.statement_type = 'INCOME'
	AND fr.period_type = 'YEAR'
	AND fr.line_item = 'Total Revenue';

-- ZNAJDŹ SPÓŁKI, DLA KTÓRYCH TOTALCASH - TOTALDEBT > 0. WYŚWIETL SYMBOL, NET CASH (GOTÓWKA MINUS DŁUG), 
-- CENE ORAZ TRAILINGPE. POSORTUJ OD NAJWIĘKSZEJ KWOTY CZYS TEJ GOTÓWKI
SELECT a.name, vr.total_cash, vr.total_debt,  
	   vr.total_cash - vr.total_debt AS net_cash, vr.current_price, vr.trailing_pe
FROM valuation_ratios vr 
JOIN assets a ON a.asset_id = vr.asset_id
WHERE vr.total_cash - vr.total_debt > 0 
	AND snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
ORDER BY net_cash DESC;

-- 10 SPÓŁEK Z NAJWYŻSZYM FCF YIELD (FREECASHFLOW / MARKETCAP) KTÓRYCH KAPITALIZACJA PRZEKRACZA 20 MLD USD
WITH najnowsze_raporty_spolek AS (
SELECT a.asset_id, a.name, a.market_cap, fr.period_end, fr.period_type, fr.statement_type, fr.line_item, 
	   ROUND((fr.value / a.market_cap ) * 100, 2) AS FCF_yield_proc,
	   ROW_NUMBER() OVER(PARTITION BY asset_id ORDER BY period_end DESC) AS ostatni_raport
FROM financial_reports fr
JOIN assets a ON a.asset_id = fr.asset_id
WHERE statement_type = 'CASH_FLOW'
	AND period_type = 'YEAR'
    AND line_item = 'Free Cash Flow'
    AND market_cap > 20000000000
)

SELECT name, FCF_yield_proc FROM najnowsze_raporty_spolek
WHERE ostatni_raport = 1
ORDER BY FCF_yield_proc DESC LIMIT 10;

-- WYŚWIETL DLA SPÓŁKI 'MSFT' ORAZ 'GOOGL' ZA TEN SAM ROK: PRZYCHODY (TOTAL REVENUE), 
-- ZYSK NETTO (NET INCOME COMMON STOCK) ORAZ WOLNE PRZEPŁYWY (FREE CASH FLOW).
SELECT a.name, report_year,
       MAX(CASE WHEN line_item = 'Total Revenue' THEN value / 1000000000 END) AS przychody_mld,
	   MAX(CASE WHEN line_item = 'Net Income' THEN value / 1000000000 END) AS zysk_netto_mld,
	   MAX(CASE WHEN line_item = 'Free Cash Flow' THEN value / 1000000000 END) AS wolne_przeplywy_mld
FROM financial_reports fr
JOIN assets a ON a.asset_id = fr.asset_id
WHERE a.symbol = 'MSFT' OR a.symbol = 'GOOGL'
GROUP BY report_year, name;

-- OBLICZ DZIENNĄ HISTORYCZNĄ ZMIENNOŚĆ LOGARYTMICZNĄ W UŁAMKU DLA WSZYSTKICH AKTYWÓW (KORELATYWNE PODZAPYTANIE)
SELECT a.symbol,
       STDDEV(LN(q.adj_close / prev.adj_close)) AS vol_dzienna
FROM daily_quotes q
JOIN daily_quotes prev
  ON prev.asset_id = q.asset_id
 AND prev.quote_date = (
       SELECT MAX(p2.quote_date) FROM daily_quotes p2
       WHERE p2.asset_id = q.asset_id AND p2.quote_date < q.quote_date
     )
JOIN assets a ON a.asset_id = q.asset_id
WHERE q.adj_close > 0 AND prev.adj_close > 0
GROUP BY a.symbol;

-- OBLICZ DZIENNĄ ZMIENNOŚĆ PROCENTOWĄ CEN AKCJI ZA OSTATNIE 3 MIESIACE
WITH roznica_dzienna AS (
SELECT asset_id, quote_date, adj_close,
	   LAG(adj_close, 1) OVER (PARTITION BY asset_id ORDER BY quote_date) AS prev_adj_close
FROM daily_quotes
WHERE quote_date > CURRENT_DATE() - INTERVAL 90 DAY
)

SELECT a.name,
       STDDEV(LN(rd.adj_close / rd.prev_adj_close)) * 100 AS proc_dzienna_zmiennosc 
FROM roznica_dzienna rd
JOIN assets a ON a.asset_id = rd.asset_id
WHERE adj_close > 0 AND prev_adj_close > 0
GROUP BY name
ORDER BY proc_dzienna_zmiennosc DESC;

-- OBLICZ DZIENNĄ ZMIENNOŚĆ PROCENTOWĄ CEN AKCJI ZA OSTATNI ROK
WITH roznica_dzienna AS (
SELECT asset_id, quote_date, adj_close,
	   LAG(adj_close, 1) OVER (PARTITION BY asset_id ORDER BY quote_date) AS prev_adj_close
FROM daily_quotes
WHERE quote_date > CURRENT_DATE() - INTERVAL 365 DAY
)

SELECT a.name,
       STDDEV((LN(rd.adj_close / rd.prev_adj_close)) * SQRT(252)) * 100 AS proc_dzienna_zmiennosc_rok 
FROM roznica_dzienna rd
JOIN assets a ON a.asset_id = rd.asset_id
WHERE adj_close > 0 AND prev_adj_close > 0
GROUP BY name
ORDER BY proc_dzienna_zmiennosc_rok DESC;

-- OBLICZ CAŁKOWITY PRZYCHÓD SEKTORA ORAZ PROCENTOWY UDZIAŁ KAŻDEJ SPÓŁKI W PRZYCHODACH JEJ SEKTORA.
WITH najnowszy_raport AS (
SELECT a.asset_id, a.name, a.sector, fr.period_end, fr.statement_type, fr.line_item, fr.value,
	   ROW_NUMBER() OVER (PARTITION BY asset_id ORDER BY period_end DESC) AS kolejnosc_raportow
FROM assets a
JOIN financial_reports fr ON a.asset_id = fr.asset_id
WHERE period_type = 'YEAR' AND line_item = 'Total Revenue' AND sector IS NOT NULL
)

SELECT name, sector, SUM(value) OVER(PARTITION BY sector) AS suma_przychodu_sektor,
	   value /  SUM(value) OVER(PARTITION BY sector) * 100 AS udzial_procent
FROM najnowszy_raport
WHERE kolejnosc_raportow = 1
ORDER BY sector, udzial_procent DESC;

-- ZNAJDŹ SPÓŁKI, KTÓRYCH WSKAŹNIK FORWARDPE JEST O CO NAJMNIEJ 25% NIŻSZY OD ICH WSKAŹNIKA TRAILINGPE,
--  A JEDNOCZEŚNIE ICH EARNINGSGROWTH JEST DODATNIE
SELECT a.symbol, a.name, vr.trailing_pe, vr.forward_pe
FROM valuation_ratios vr 
JOIN assets a ON a.asset_id = vr.asset_id
WHERE forward_pe <= trailing_pe * 0.75 AND
	vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
    AND trailing_pe > 0 AND forward_pe > 0
ORDER BY trailing_pe - forward_pe / trailing_pe DESC;

-- PODAJ 4 KWARTYLE WEDŁUG SEKTOROWE WEDŁUG WSKAŹNIKA DEBTTOEQUITY
WITH kwartyle AS (
SELECT a.sector, vr.debt_to_equity,
	   NTILE(4) OVER(PARTITION BY a.sector ORDER BY debt_to_equity) AS kwartyl_sektor
FROM valuation_ratios vr
JOIN assets a ON a.asset_id = vr.asset_id
WHERE debt_to_equity IS NOT NULL AND debt_to_equity >= 0
)

SELECT sector, kwartyl_sektor, COUNT(*) AS ilosc_spolek,
	   MIN(debt_to_equity) AS min_dlug,
       MAX(debt_to_equity) AS max_dlug
FROM kwartyle
GROUP BY sector, kwartyl_sektor;

-- OBLICZ ŚREDNIĄ MARŻĘ ZYSKU  ORAZ JEJ ODCHYLENIE STANDARDOWE W RAMACH KAŻDEGO SEKTORA. 
-- WYŚWIETL SPÓŁKI, KTÓRYCH GROSSMARGINS JEST O CO NAJMNIEJ 2 ODCHYLENIA STANDARDOWE WYŻSZE OD ŚREDNIEJ DLA ICH SEKTORA
WITH dane_sektor AS (
	SELECT a.name, a.sector, vr.gross_margin,
		AVG(vr.gross_margin) OVER (PARTITION BY a.sector) AS srednia_sektor,
		STDDEV(vr.gross_margin) OVER (PARTITION BY a.sector) AS odchylenie_sektor
	FROM valuation_ratios vr
	JOIN assets a ON a.asset_id = vr.asset_id
	WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
)

SELECT * 
FROM dane_sektor
WHERE gross_margin >=  (2 * odchylenie_sektor ) + srednia_sektor;

-- STWÓRZ METRYKĘ 'WYNIK_STABILOSCI' (OD 0 DO 4) DLA SPÓŁEK NA PODSTAWIE WARUNKÓW FINANSOWYCH
WITH punktacja AS (
SELECT a.name, 
	vr.current_ratio AS biezaca_plynnosc_finansowa, 
    vr.debt_to_equity AS zadluzenie_kapitalu_wlasnego, 
    vr.profit_margin AS marza_zysku, 
    vr.return_on_equity AS zysk_netto,
	(CASE WHEN current_ratio > 1.5  THEN 1 ELSE 0 END) +
	(CASE WHEN debt_to_equity < 30  THEN 1 ELSE 0 END) +
	(CASE WHEN profit_margin > 0.2 THEN 1 ELSE 0 END) +
	(CASE WHEN return_on_equity > 0.20 THEN 1 ELSE 0 END) AS punkty
FROM valuation_ratios vr
JOIN assets a ON a.asset_id = vr.asset_id
WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
)

SELECT name, biezaca_plynnosc_finansowa, zadluzenie_kapitalu_wlasnego, marza_zysku, zysk_netto,
	(CASE WHEN punkty = 4  THEN 'SOLIDNA' 
		  WHEN punkty = 3  THEN 'NORMALNA' 
          WHEN punkty <= 2 THEN 'RYZYKOWNA'
	END) AS ocena_spolki
FROM punktacja
ORDER BY punkty DESC;

-- ZNAJDŹ SPÓŁKI ZE WZROSTEM PRZYCHODÓW W KAŻDYM Z 3 OSTATNICH KWARTAŁÓW I PRZEDSTAW JEJ WYNIKI W TYM PRZEDZIALE CZASOWYM
WITH najnowsze_raporty AS (
    SELECT a.asset_id, a.symbol, a.name, fr.period_end,
        CONCAT(fr.report_year, '.', fr.period_type) AS rok_kwartal, fr.value,
        ROW_NUMBER() OVER (PARTITION BY fr.asset_id ORDER BY fr.period_end DESC) AS ranking,
        fr.value - LAG(fr.value, 1) OVER (PARTITION BY fr.asset_id ORDER BY fr.period_end ASC) AS wzrost
    FROM financial_reports fr
    JOIN assets a ON a.asset_id = fr.asset_id
    WHERE fr.statement_type = 'INCOME' 
		AND fr.line_item = 'Total Revenue' 
		AND fr.period_type IN ('Q1', 'Q2', 'Q3', 'Q4')
), 
spolki_wzrostowe AS (
    SELECT asset_id
    FROM najnowsze_raporty
    WHERE ranking IN (1, 2, 3) AND wzrost > 0
    GROUP BY asset_id
    HAVING COUNT(*) = 3
)

SELECT nr.name, 
    CONCAT(MAX(CASE WHEN nr.ranking = 3 THEN nr.rok_kwartal END), ' - ', 
        MAX(CASE WHEN nr.ranking = 1 THEN nr.rok_kwartal END)) AS przedzial_czasowy_wzrostu,
    MAX(CASE WHEN nr.ranking = 4 THEN nr.rok_kwartal END) AS kwartal_bazowy,
    ROUND(MAX(CASE WHEN nr.ranking = 4 THEN nr.value END) / 1000000.0, 2) AS wartosc_baza_mln,
    MAX(CASE WHEN nr.ranking = 3 THEN nr.rok_kwartal END) AS pierwsze_wyniki,
    ROUND(MAX(CASE WHEN nr.ranking = 3 THEN nr.value END) / 1000000.0, 2) AS wartosc_k1_mln,
    MAX(CASE WHEN nr.ranking = 2 THEN nr.rok_kwartal END) AS drugie_wyniki,
    ROUND(MAX(CASE WHEN nr.ranking = 2 THEN nr.value END) / 1000000.0, 2) AS wartosc_k2_mln,
    MAX(CASE WHEN nr.ranking = 1 THEN nr.rok_kwartal END) AS trzecie_wyniki,
    ROUND(MAX(CASE WHEN nr.ranking = 1 THEN nr.value END) / 1000000.0, 2) AS wartosc_k3_mln,
    ROUND((
            (MAX(CASE WHEN nr.ranking = 1 THEN nr.value END) - MAX(CASE WHEN nr.ranking = 4 THEN nr.value END)) 
            / MAX(CASE WHEN nr.ranking = 4 THEN nr.value END)) * 100.0, 2) AS procent_wzrost_skumulowany
FROM najnowsze_raporty nr
JOIN spolki_wzrostowe sw ON nr.asset_id = sw.asset_id
WHERE nr.ranking IN (1, 2, 3, 4)
GROUP BY nr.asset_id, nr.symbol, nr.name
ORDER BY procent_wzrost_skumulowany DESC;

-- OBLICZ DYSTRYBUANTE WYCENY W RAMACH KAŻDEGO SEKTORA WSKAŻAŁA SPÓŁKI ZNAJDUJĄCE 
-- SIĘ W NAJNIŻSZYCH 10% DANEGO SEKTORA (NAJTAŃSZE DLA SEKTORA), ALE JEDNOCZEŚNIE POSIADAJĄCE MARŻĘ OPERACYJNĄ (OPERATINGMARGINS) 
-- W NAJWYŻSZYCH 25% TEGO SAMEGO SEKTORA
WITH dystrybuanty AS (
	SELECT a.name, a.sector, vr.trailing_pe, vr.operating_margin,
		   CUME_DIST() OVER(PARTITION BY sector ORDER BY trailing_pe) AS dystrybuanta_trailing_pe,
		   CUME_DIST() OVER(PARTITION BY sector ORDER BY operating_margin DESC) AS dystrybuanta_operating_margin
	FROM valuation_ratios vr
	JOIN assets a ON vr.asset_id = a.asset_id
	WHERE vr.snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
		AND trailing_pe  IS NOT NULL AND operating_margin IS NOT NULL
)

SELECT name, sector, trailing_pe, operating_margin, dystrybuanta_trailing_pe, dystrybuanta_operating_margin,
	   CASE WHEN dystrybuanta_trailing_pe <= 0.1 AND dystrybuanta_operating_margin <= 0.25 THEN 'OKAZJA' ELSE 'NORMALNA' END AS status_okazji
FROM dystrybuanty
WHERE dystrybuanta_trailing_pe  <= 0.1 AND dystrybuanta_operating_margin <= 0.25
ORDER BY sector, trailing_pe;

-- OBLICZ PROCENT SKŁADANY DLA 20 LAT DLA KAPITAŁU POCZĄTKOWEGO 1000 USD PRZY ŚREDNIEJ STOPOCIE ZWROTU SEKTORA 'TECHNOLOGY'
WITH RECURSIVE skrajne_ceny AS (
	SELECT DISTINCT
		a.asset_id, a.sector, a.market_cap,
		FIRST_VALUE(adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC) AS cena_poczatek,
		LAST_VALUE(adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC 
			ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS cena_koniec
	FROM daily_quotes q
    JOIN assets a ON q.asset_id = a.asset_id
	WHERE sector = 'Technology' AND quote_date >= CURRENT_DATE() - INTERVAL 365 DAY
), roczna_stopa_spolki AS (
	SELECT sector,
		   AVG((cena_koniec - cena_poczatek) / cena_poczatek) AS roczna_stopa
	FROM skrajne_ceny
	GROUP BY sector
), rekurencja AS (
	SELECT 0 AS rok, CAST(1000.00 AS DOUBLE) AS kapital, roczna_stopa FROM roczna_stopa_spolki
    UNION ALL 
	SELECT rok + 1, kapital * (1 + roczna_stopa), roczna_stopa 
    FROM rekurencja 
    WHERE rok < 20
)

SELECT *
FROM rekurencja;

-- ZWRÓĆ JEDEN REKORD DLA KAŻDEGO SEKTORA ZAWIERAJĄCE TABLICĘ OBIEKTÓW JSON DLA WSZYSTKICH SPÓŁEK W DANYM SEKTORZE
SELECT a.sector,
    COUNT(a.asset_id) AS liczba_spolek,
    JSON_ARRAYAGG(
        JSON_OBJECT(
            'symbol', a.symbol,
            'market_cap', a.market_cap,
            'current_price', vr.current_price
        )
    ) AS spolki_json
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE a.sector IS NOT NULL 
  AND vr.snapshot_date = (
      SELECT MAX(snapshot_date) 
      FROM valuation_ratios
  )
GROUP BY a.sector
ORDER BY liczba_spolek DESC;

-- WYKONAJ AGREGACJĘ ŚREDNIEJ KAPITALIZACJI ORAZ MEDIANY WSKAŹNIKA TRAILINGPE Z GRUPOWANIEM SECTOR, INDUSTRY WITH ROLLUP. UŻYJ GROUPING() LUB COALESCE(), ABY OZNACZYĆ WYNIKI SUMA CZĘŚCIOWA SEKTORA ORAZ SUMA CAŁKOWITA BAZY
WITH najnowsza_wycena AS (
    SELECT asset_id, trailing_pe
    FROM valuation_ratios
    WHERE trailing_pe IS NOT NULL
      AND snapshot_date = (SELECT MAX(snapshot_date) FROM valuation_ratios)
)
SELECT 
    CASE 
        WHEN GROUPING(a.sector) = 1 THEN 'SUMA CAŁKOWITA BAZY'
        ELSE a.sector 
    END AS Sektor,
    
    CASE 
        WHEN GROUPING(a.sector) = 1 THEN '-'
        WHEN GROUPING(a.industry) = 1 THEN 'SUMA CZĘŚCIOWA SEKTORA'
        ELSE a.industry 
    END AS Branza,
    
    AVG(a.market_cap) AS sred_market_cap,
    AVG(nw.trailing_pe) AS sred_trailing_pe
FROM assets a
JOIN najnowsza_wycena nw ON a.asset_id = nw.asset_id
WHERE a.sector IS NOT NULL 
  AND a.industry IS NOT NULL
GROUP BY a.sector, a.industry WITH ROLLUP;

-- OBLICZ KOWARIANCJĘ ORAZ KORELACJĘ LINIOWĄ PEERSONA POMIĘDZY MARŻĄ ZYSKU A WSKAŹNIKIEM TRAILINGPE W RAMACH SEKTORA USŁUG FINANSOWYCH 
SELECT a.sector,
	AVG(vr.profit_margin * vr.trailing_pe) - (AVG(vr.profit_margin) * AVG(vr.trailing_pe)) AS kowiarancja,
    (AVG(vr.profit_margin * vr.trailing_pe) - (AVG(vr.profit_margin) * AVG(vr.trailing_pe))) 
		/ (STDDEV_POP(vr.profit_margin) * STDDEV_POP(vr.trailing_pe)) AS korelacja_pearsona
FROM assets a
JOIN valuation_ratios vr ON a.asset_id = vr.asset_id
WHERE snapshot_date = (SELECT MAX(vr.snapshot_date) FROM valuation_ratios)
	AND sector = "Financial Services"
    AND vr.profit_margin IS NOT NULL AND vr.trailing_pe IS NOT NULL
GROUP BY a.sector;

-- OBLICZ ILE DNI DZIELI DATĘ SPRAWOZDANIA OD OSTATNIEGO DNIA DANEGO MIESIĄC ORAZ W JAKI DZIEŃ TYGODNIA NAJCCZĘŚCIEJ SPÓŁKI ZAMYKAJĄ SWÓJ ROK OBROTOWY
WITH dane_kalendarzowe AS (
SELECT period_end, period_type, statement_type, 
	   LAST_DAY(period_end) AS ostatni_dzien_miesiaca,
	   DAYNAME(period_end) AS dzien_tygodnia,
	   DATEDIFF(LAST_DAY(period_end), period_end) AS roznica_dni
FROM financial_reports 
WHERE statement_type = 'INCOME' AND period_type = 'YEAR'
)

SELECT dzien_tygodnia,  AVG(roznica_dni) AS srednia_roznica_dni, COUNT(*) AS ilosc_dni_tygodnia 
FROM dane_kalendarzowe
GROUP BY dzien_tygodnia
ORDER BY ilosc_dni_tygodnia DESC;

-- UŻYJ FUNKCJI GROUP_CONCAT(), ABY DLA KAŻDEGO SEKTORA UTWORZYĆ JEDEN CIĄG TEKSTOWY ZAWIERAJĄCY SYMBOLE 5 NAJWIĘKSZYCH SPÓŁEK (POD WZGLĘDEM MARKETCAP), SEPAROWANE MYŚLNIKIEM Z ICH KAPITALIZACJĄ W NAWIASIE (NP. 'AAPL ($3.0T) - MSFT ($2.8T)'
WITH ranking_spolek_sektor AS (
	SELECT symbol, sector, market_cap,
		   ROW_NUMBER() OVER(PARTITION BY sector ORDER BY market_cap DESC) AS ranking_sektor
	FROM assets
    WHERE asset_type = 'STOCK' AND sector IS NOT NULL AND market_cap IS NOT NULL
)

SELECT GROUP_CONCAT(CONCAT(symbol, ' ($', 
		ROUND(market_cap / 1000000000000, 2), ')')
        SEPARATOR ' - ') AS top5_spolek_sektorowych_pod_wzgledem_kapitalizacji
FROM ranking_spolek_sektor
WHERE ranking_sektor <= 5
GROUP BY sector;

-- -- ###############               WIDOKI               ###############

-- STWÓRZ WIDOK v_public_stock_metrics, KTÓRY UDOSTĘPNIA WSZYSTKIE METRYKI FINANSOWE SPÓŁEK, ALE ZAMIAST DOKŁADNEJ KWOTY DŁUGU ORAZ PRZYCHODÓW, 
-- MASKUJE JE I PRZEKSZTAŁCA NA SKALĘ LOGARYTMICZNĄ LUB ZAOKRĄGLA DO PEŁNYCH MILIARDÓW, UKRYWAJĄC WRAŻLIWE DANE PRZED ZEWNĘTRZNYMI UŻYTKOWNIKAMI
CREATE VIEW v_public_stock_metrics AS
SELECT  a.symbol, a.name, a.sector,
    -- Maskowanie kapitalizacji i długu do pełnych miliardów
    ROUND(a.market_cap / 1000000000, 2) AS kapitalizacja_mld,
    ROUND(v.total_debt / 1000000000, 2) AS dlug_mld,
    -- Przychody z tabeli financial_reports (ostatni roczny rachunek wyników)
    ROUND(fr.value / 1000000000, 2) AS przychody_mld,
    v.debt_to_equity,
    v.trailing_pe
FROM assets a
LEFT JOIN valuation_ratios v ON v.asset_id = a.asset_id
LEFT JOIN (
    SELECT asset_id, value 
    FROM financial_reports 
    WHERE statement_type = 'INCOME' 
      AND line_item = 'Total Revenue' 
      AND period_type = 'YEAR'
) fr ON fr.asset_id = a.asset_id
WHERE a.asset_type = 'STOCK';

-- STWÓRZ WIDOK v_healthy_large_caps, KTÓRY FILTRUJE SPÓŁKI O KAPITALIZACJI > 10 MLD USD ORAZ WSKAŹNIKU DEBTTOEQUITY < 100
CREATE VIEW v_healthy_large_caps AS
SELECT asset_id, symbol, name, market_cap, exchange, is_active
FROM assets
WHERE asset_type = 'STOCK' AND market_cap > 10000000000 
WITH CHECK OPTION;

-- -- ###############               TRIGGERY               ###############

-- STWÓRZ TABELĘ LOGÓW PRICE_HISTORY_LOG ORAZ TRIGGER BEFORE_PRICE_UPDATE, KTÓRY W MOMENCIE ZMIANY CURRENTPRICE W TABELI PROFILI ZAPISZE DANE

-- TWORZENIE TABELI LOGÓW HISTORII ZMIAN CEN
CREATE TABLE IF NOT EXISTS price_history_log (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    symbol VARCHAR(20) NOT NULL,
    old_price DECIMAL(12, 4),
    new_price DECIMAL(12, 4),
    pct_change DECIMAL(8, 4),
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- TWORZENIE TRIGGERA PRZECHWYTUJĄCEGO AKTUALIZACJĘ CENY
DELIMITER $$

CREATE TRIGGER BEFORE_PRICE_UPDATE
BEFORE UPDATE ON valuation_ratios
FOR EACH ROW
BEGIN
    DECLARE v_symbol VARCHAR(20);

    IF OLD.current_price IS NOT NULL 
       AND NEW.current_price IS NOT NULL 
       AND OLD.current_price <> NEW.current_price 
       AND OLD.current_price > 0 THEN
       
        SELECT symbol INTO v_symbol 
        FROM assets 
        WHERE asset_id = NEW.asset_id;

        INSERT INTO price_history_log (
            symbol, 
            old_price, 
            new_price, 
            pct_change, 
            changed_at
        )
        VALUES (
            v_symbol,
            OLD.current_price,
            NEW.current_price,
            ((NEW.current_price - OLD.current_price) / OLD.current_price) * 100.0,
            NOW()
        );
    END IF;
END $$

DELIMITER ;

-- AKTUALIZACJA CENY SPÓŁKI W TABELI VALUAITIONA_RATIOS
UPDATE valuation_ratios 
SET current_price = current_price * 1.05 
WHERE asset_id = 1;

-- SPRAWDZENIE CZY TRIGGER AUTOMATYCZNIE WYGENEROWAŁ WIERSZ W TABELI LOGÓW
SELECT * FROM price_history_log;

-- ###############               PROCEDURY SKŁADOWANE               ###############

-- NAPISZ PROCEDURĘ SKŁADOWANĄ, KTÓRA POBIERZE DANE DLA WYBRANEJ SPÓŁKI I PRZY UŻYCIU DYNAMICZNEGO SQL 
-- PRZEKSZTAŁCI JE W TABELĘ GDZIE KOLUMNAMI SĄ LATA, A WIERSZAMI POZYCJE SPRAWOZDANIA
DELIMITER $$

CREATE PROCEDURE sp_pivoted_financials(
    IN p_symbol VARCHAR(20)
)
BEGIN
    -- Resetowanie zmiennych sesyjnych przed wykonaniem
    SET @cols = NULL;
    SET @p_symbol = p_symbol;

    -- Dynamiczne wygenerowanie listy kolumn-lat dla danej spółki
    SELECT GROUP_CONCAT(
        DISTINCT CONCAT(
            'MAX(CASE WHEN fr.report_year = ', fr.report_year, ' THEN fr.value END) AS `', fr.report_year, '`'
        )
        ORDER BY fr.report_year ASC
        SEPARATOR ', '
    )
    INTO @cols
    FROM financial_reports fr
    JOIN assets a ON a.asset_id = fr.asset_id
    WHERE a.symbol = p_symbol 
      AND fr.period_type = 'YEAR';

    -- Zabezpieczenie na przypadek braku danych w bazie dla podanego symbolu
    IF @cols IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Brak rocznych raportów finansowych (YEAR) dla podanej spółki.';
    ELSE
        -- Składanie tekstu dynamicznego zapytania SQL
        SET @sql = CONCAT(
            'SELECT ',
            '    fr.statement_type AS typ_sprawozdania, ',
            '    fr.line_item AS pozycja, ',
            '    ', @cols, ' ',
            'FROM financial_reports fr ',
            'JOIN assets a ON a.asset_id = fr.asset_id ',
            'WHERE a.symbol = ? AND fr.period_type = \'YEAR\' ',
            'GROUP BY fr.statement_type, fr.line_item ',
            'ORDER BY fr.statement_type, fr.line_item;'
        );

        -- Przygotowanie, wykonanie i zwolnienie zasobów zapytania
        PREPARE stmt FROM @sql;
        EXECUTE stmt USING @p_symbol;
        DEALLOCATE PREPARE stmt;
    END IF;
END $$

DELIMITER ;

CALL sp_pivoted_financials('AAPL');

-- NAPISZ PROCEDURĘ SPRAWDZAJĄCĄ POPRAWNOŚĆ SPRAWOZDANIA FINANSOWEGO, KTÓRA PRZEGLĄDA BAZĘ I JEŚLI 
-- ZNAJDZIE SPÓŁKĘ Z PRZYCHODAMI MNIEJSZYMI NIŻ ZYSK NETTO, RZUCI WYJĄTEK BAZODANOWY
DELIMITER $$

CREATE PROCEDURE sp_sprawdz_poprawnosc_sprawozdan()
BEGIN
    DECLARE liczba_nieprawidlowych INT DEFAULT 0;

    SELECT COUNT(*)
    INTO liczba_nieprawidlowych
    FROM (
        SELECT 
            asset_id,
            period_end,
            period_type,
            MAX(CASE WHEN line_item = 'Total Revenue' THEN value END) AS calkowite_przychody,
            MAX(CASE WHEN line_item = 'Net Income' THEN value END) AS zysk_netto
        FROM financial_reports
        WHERE statement_type = 'INCOME'
          AND line_item IN ('Total Revenue', 'Net Income')
        GROUP BY asset_id, period_end, period_type
    ) AS ocenione_raporty
    WHERE calkowite_przychody IS NOT NULL 
      AND zysk_netto IS NOT NULL 
      AND calkowite_przychody < zysk_netto;

    IF liczba_nieprawidlowych > 0 THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'BŁĄD SPRAWOZDANIA FINANSOWEGO! Wykryto spółkę, której przychody są mniejsze niż zysk netto.';
    END IF;

END $$

DELIMITER ;

-- STWÓRZ PROCEDURĘ SKŁADOWANĄ Z UŻYCIEM KURSORA, KTÓRA PRZEITERUJE PO WSZYSTKICH TABELACH BAZY DANYCH I AUTOMATYCZNIE 
-- WYKONA NA NICH POLECENIE OPTYMALIZACYJNE OPTIMIZE TABLE W CELE DEFRAGMANTACJI PAMIĘC
DELIMITER $$

CREATE PROCEDURE sp_optymalizuj_tabele_bazy()
BEGIN
    DECLARE koniec INT DEFAULT 0;
    DECLARE nazwa_tabeli VARCHAR(64);

    DECLARE kursor_tabel CURSOR FOR 
        SELECT TABLE_NAME 
        FROM INFORMATION_SCHEMA.TABLES 
        WHERE TABLE_SCHEMA = DATABASE() 
          AND TABLE_TYPE = 'BASE TABLE';

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET koniec = 1;

    OPEN kursor_tabel;

    petla_odczytu: LOOP
        FETCH kursor_tabel INTO nazwa_tabeli;
        
        IF koniec = 1 THEN
            LEAVE petla_odczytu;
        END IF;

        SET @sql_zapytanie = CONCAT('OPTIMIZE TABLE ', nazwa_tabeli);
        PREPARE stmt FROM @sql_zapytanie;
        EXECUTE stmt;
        DEALLOCATE PREPARE stmt;

    END LOOP;

    CLOSE kursor_tabel;
END $$

DELIMITER ;

-- ###############               DOŚWIADCZENIE INDEX               ###############
-- STWÓRZ INDEKS NA COLUMNIE SECTOR ORAZ MARKETCAP A NASTĘPNIE PORÓWNAJ W EXPLAIN ANALYZE CZAS WYKONANIA BEZ INDEKSU, Z INDEKSEM DOMYŚLNYM ORAZ Z PRZYMUSOWYM UŻYCIEM INDEKSU (FORCE INDEX(...))

-- ANALIZA KONCENTRACJI SEKTOROWEJ I RANKING TOP 5 SPÓŁEK KAŻDEGO SEKTORA POD WZGLĘDEM WSKAŹNIKA DOMINACJI RYNKOWEJ ORAZ SKUMULOWANEJ KAPITALIZACJI
EXPLAIN ANALYZE
WITH obliczenia AS (
	SELECT name, sector, market_cap,
		   SUM(market_cap) OVER (PARTITION BY sector) AS kapitalizacja_sektora,
		   SUM(market_cap) OVER(PARTITION BY sector ORDER BY market_cap ASC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS skumulowana_kapitalizacja,
		   ROW_NUMBER() OVER (PARTITION BY sector ORDER BY market_cap DESC) AS pozycja_w_sektorze
	FROM assets IGNORE INDEX (idx_assets_sector_marketcap)
	WHERE sector IS NOT NULL AND market_cap IS NOT NULL 
)

SELECT name, sector, kapitalizacja_sektora, skumulowana_kapitalizacja,
       kapitalizacja_sektora - market_cap AS kapitalizacja_konkurencji,
      market_cap / (kapitalizacja_sektora - market_cap) AS wskaznik_dominacji
FROM obliczenia
WHERE pozycja_w_sektorze <= 5
ORDER BY sector, wskaznik_dominacji DESC;

-- Z INDEKSEM DOMYŚLNYM
EXPLAIN ANALYZE
WITH obliczenia AS (
	SELECT name, sector, market_cap,
		   SUM(market_cap) OVER (PARTITION BY sector) AS kapitalizacja_sektora,
		   SUM(market_cap) OVER(PARTITION BY sector ORDER BY market_cap ASC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS skumulowana_kapitalizacja,
		   ROW_NUMBER() OVER (PARTITION BY sector ORDER BY market_cap DESC) AS pozycja_w_sektorze
	FROM assets
	WHERE sector IS NOT NULL AND market_cap IS NOT NULL 
)

SELECT name, sector, kapitalizacja_sektora, skumulowana_kapitalizacja,
       kapitalizacja_sektora - market_cap AS kapitalizacja_konkurencji,
      market_cap / (kapitalizacja_sektora - market_cap) AS wskaznik_dominacji
FROM obliczenia
WHERE pozycja_w_sektorze <= 5
ORDER BY sector, wskaznik_dominacji DESC;

-- Z PRZYMUSOWYM UŻYCIEM INDEKSU (FORCE INDEX(...))
CREATE INDEX idx_assets_sector_marketcap 
ON assets (sector, market_cap);

EXPLAIN ANALYZE
WITH obliczenia AS (
	SELECT name, sector, market_cap,
		   SUM(market_cap) OVER (PARTITION BY sector) AS kapitalizacja_sektora,
		   SUM(market_cap) OVER(PARTITION BY sector ORDER BY market_cap ASC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS skumulowana_kapitalizacja,
		   ROW_NUMBER() OVER (PARTITION BY sector ORDER BY market_cap DESC) AS pozycja_w_sektorze
	FROM assets FORCE INDEX (idx_assets_sector_marketcap)
	WHERE sector IS NOT NULL AND market_cap IS NOT NULL 
)

SELECT name, sector, kapitalizacja_sektora, skumulowana_kapitalizacja,
       kapitalizacja_sektora - market_cap AS kapitalizacja_konkurencji,
      market_cap / (kapitalizacja_sektora - market_cap) AS wskaznik_dominacji
FROM obliczenia
WHERE pozycja_w_sektorze <= 5
ORDER BY sector, wskaznik_dominacji DESC;

-- WNIOSKI
-- 									1.IGNORE	2.NO INDEX	3. INDEX
-- Odczytane wiersze z tabeli		1419	    1419	    1246
-- Szacowany koszt (Cost)			146	        146   	 	561
-- Całkowity czas (Total time)		~23.5 ms	~20.9 ms	~20.7 ms

-- DOŚWIADCZENIE NR. 2 (WIĘKSZE NATĘŻENIE DANYCH)

-- OBLICZ MAKSYMALNE HISTORYCZNE OBSUNIĘCIE KAPITAŁU DLA WSZYSTKICH AKCJI I WYTYPUJ 10 SPÓŁEK Z NAJWIĘKSZYM KRACHEM W HISTORII
EXPLAIN ANALYZE
WITH kroczacy_szczyt AS (
    SELECT a.symbol, q.quote_date, q.adj_close,
        MAX(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC 
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS historyczny_szczyt
    FROM daily_quotes q IGNORE INDEX (idx_dq_asset_date_close)
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'STOCK'
),obliczanie_spadku AS (
    SELECT symbol, quote_date,
        (adj_close - historyczny_szczyt) / historyczny_szczyt AS biezece_obsuniecie
    FROM kroczacy_szczyt
    WHERE historyczny_szczyt > 0
)
SELECT symbol, MIN(biezece_obsuniecie) AS maximum_drawdown
FROM obliczanie_spadku
GROUP BY symbol
ORDER BY maximum_drawdown ASC
LIMIT 10;

-- Z INDEKSEM DOMYŚLNYM
EXPLAIN ANALYZE
WITH kroczacy_szczyt AS (
    SELECT a.symbol, q.quote_date, q.adj_close,
        MAX(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC 
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS historyczny_szczyt
    FROM daily_quotes q
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'STOCK'
),obliczanie_spadku AS (
    SELECT symbol, quote_date,
        (adj_close - historyczny_szczyt) / historyczny_szczyt AS biezece_obsuniecie
    FROM kroczacy_szczyt
    WHERE historyczny_szczyt > 0
)
SELECT symbol, MIN(biezece_obsuniecie) AS maximum_drawdown
FROM obliczanie_spadku
GROUP BY symbol
ORDER BY maximum_drawdown ASC
LIMIT 10;

-- Z PRZYMUSOWYM UŻYCIEM INDEKSU (FORCE INDEX(...))
CREATE INDEX idx_dq_asset_date_close 
ON daily_quotes (asset_id, quote_date, adj_close);

EXPLAIN ANALYZE
WITH kroczacy_szczyt AS (
    SELECT a.symbol, q.quote_date, q.adj_close,
        MAX(q.adj_close) OVER (PARTITION BY q.asset_id ORDER BY q.quote_date ASC 
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS historyczny_szczyt
    FROM daily_quotes q FORCE INDEX (idx_dq_asset_date_close)
    JOIN assets a ON a.asset_id = q.asset_id
    WHERE a.asset_type = 'STOCK'
), obliczanie_spadku AS (
    SELECT symbol, quote_date,
        (adj_close - historyczny_szczyt) / historyczny_szczyt AS biezece_obsuniecie
    FROM kroczacy_szczyt
    WHERE historyczny_szczyt > 0
)
SELECT symbol, MIN(biezece_obsuniecie) AS maximum_drawdown
FROM obliczanie_spadku
GROUP BY symbol
ORDER BY maximum_drawdown ASC
LIMIT 10;

-- WNIOSKI
-- 										1.IGNORE	2.NO INDEX	3. INDEX
-- Przetworzone wiersze w tabeli 		184 940		184 951		184 955
-- Szacowany koszt odczytu (cost)		17 859		17 860		61 359
-- Całkowity czas wykonania zapytania	~459 ms		~457 ms		~453 ms

