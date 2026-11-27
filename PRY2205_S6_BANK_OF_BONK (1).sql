ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/YYYY';

PROMPT
PROMPT ================================================================
PROMPT CASO 1: REPORTERIA DE CLIENTES
PROMPT ================================================================
PROMPT Ingrese la cantidad minima de transacciones requeridas.
UNDEFINE MIN_TRANSACCIONES

/*
Se consideran las transacciones del año calendario inmediatamente anterior.
La subconsulta utiliza INTERSECT para seleccionar tarjetas que cumplen
simultáneamente ambas condiciones:
  a) Alcanzar la cantidad mínima de transacciones.
  b) Registrar al menos un Avance en Efectivo o Super Avance en Efectivo.
*/

SELECT
    INITCAP(TRIM(c.pnombre || ' ' || c.appaterno || ' ' ||
                 NVL(c.apmaterno, ''))) AS "Nombre Cliente",

    TO_CHAR(c.numrun, 'FM99G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''') || '-' ||
            UPPER(c.dvrun) AS "RUT Cliente",

    UPPER(TO_CHAR(c.fecha_inscripcion, 'MON-YYYY',
                  'NLS_DATE_LANGUAGE=SPANISH')) AS "Fecha Inscripcion",

    CASE
        WHEN c.cod_region IN (1, 2, 3, 4, 15) THEN 'Zona Norte'
        WHEN c.cod_region IN (5, 6, 7, 8, 13, 16) THEN 'Zona Centro'
        WHEN c.cod_region IN (9, 10, 11, 12, 14) THEN 'Zona Sur'
        ELSE 'Sin Clasificar'
    END AS "Zona Cliente",

    tip.nombre_tipo_cliente AS "Tipo Cliente",

    COUNT(tr.nro_transaccion) AS "Transacciones",

    tc.nro_tarjeta AS "Numero Tarjeta",

    '$' || TO_CHAR(tc.cupo_compra, 'FM999G999G999G990',
                   'NLS_NUMERIC_CHARACTERS='',.''') AS "Cupo Compra",

    '$' || TO_CHAR(tc.cupo_disp_compra, 'FM999G999G999G990',
                   'NLS_NUMERIC_CHARACTERS='',.''') AS "Cupo Disponible",

    CASE
        WHEN tc.cupo_compra = 0 THEN 0
        ELSE ROUND((tc.cupo_disp_compra / tc.cupo_compra) * 100)
    END AS "Disponibilidad %"

FROM
    (
        SELECT nro_tarjeta
        FROM TRANSACCION_TARJETA_CLIENTE
        WHERE fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
          AND fecha_transaccion < TRUNC(SYSDATE, 'YYYY')
        GROUP BY nro_tarjeta
        HAVING COUNT(*) >= &MIN_TRANSACCIONES

        INTERSECT

        SELECT DISTINCT tr2.nro_tarjeta
        FROM TRANSACCION_TARJETA_CLIENTE tr2
        JOIN TIPO_TRANSACCION_TARJETA tt2
          ON tt2.cod_tptran_tarjeta = tr2.cod_tptran_tarjeta
        WHERE tr2.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
          AND tr2.fecha_transaccion < TRUNC(SYSDATE, 'YYYY')
          AND tt2.nombre_tptran_tarjeta IN
              ('Avance en Efectivo', 'Súper Avance en Efectivo')
    ) tarjetas_seleccionadas

JOIN TARJETA_CLIENTE tc
  ON tc.nro_tarjeta = tarjetas_seleccionadas.nro_tarjeta
JOIN CLIENTE c
  ON c.numrun = tc.numrun
JOIN TIPO_CLIENTE tip
  ON tip.cod_tipo_cliente = c.cod_tipo_cliente
JOIN TRANSACCION_TARJETA_CLIENTE tr
  ON tr.nro_tarjeta = tc.nro_tarjeta
 AND tr.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
 AND tr.fecha_transaccion < TRUNC(SYSDATE, 'YYYY')

GROUP BY
    c.pnombre,
    c.appaterno,
    c.apmaterno,
    c.numrun,
    c.dvrun,
    c.fecha_inscripcion,
    c.cod_region,
    tip.nombre_tipo_cliente,
    tc.nro_tarjeta,
    tc.cupo_compra,
    tc.cupo_disp_compra

ORDER BY
    COUNT(tr.nro_transaccion) DESC,
    CASE
        WHEN c.cod_region IN (1, 2, 3, 4, 15) THEN 'Zona Norte'
        WHEN c.cod_region IN (5, 6, 7, 8, 13, 16) THEN 'Zona Centro'
        WHEN c.cod_region IN (9, 10, 11, 12, 14) THEN 'Zona Sur'
        ELSE 'Sin Clasificar'
    END ASC,
    INITCAP(TRIM(c.pnombre || ' ' || c.appaterno || ' ' ||
                 NVL(c.apmaterno, ''))) ASC;

PROMPT
PROMPT ================================================================
PROMPT CASO 2: RESUMEN DE COMPRA
PROMPT ================================================================

/*
Se limpia el resumen para permitir ejecutar nuevamente el proceso sin
duplicar registros. Se incorporan clientes inscritos dentro de los
10 años calendario anteriores (sin incluir el año actual) y que posean
al menos una tarjeta BCARD.

Las transacciones consideran solamente el año calendario anterior.
El LEFT JOIN permite mantener a los clientes que no registraron operaciones,
asignándoles un monto acumulado igual a cero.
*/

DELETE FROM RESUMEN_COMPRA_AVANCE_PUNTOS;

INSERT INTO RESUMEN_COMPRA_AVANCE_PUNTOS
    (run_cliente,
     nombre_cliente,
     monto_compras_avances,
     categorizacion_cliente,
     puntos)

SELECT
    TO_CHAR(c.numrun, 'FM99G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''') || '-' ||
            LOWER(c.dvrun) AS run_cliente,

    INITCAP(TRIM(c.pnombre || ' ' ||
                 NVL(c.snombre || ' ', '') ||
                 c.appaterno || ' ' ||
                 NVL(c.apmaterno, ''))) AS nombre_cliente,

    '$' || TO_CHAR(NVL(mov.monto_acumulado, 0),
                   'FM999G999G999G990',
                   'NLS_NUMERIC_CHARACTERS='',.''')
        AS monto_compras_avances,

    CASE
        WHEN NVL(mov.monto_acumulado, 0) < 100000
            THEN 'SIN CATEGORIA'
        WHEN NVL(mov.monto_acumulado, 0) <= 1000000
            THEN 'BRONCE'
        WHEN NVL(mov.monto_acumulado, 0) <= 4000000
            THEN 'PLATA'
        WHEN NVL(mov.monto_acumulado, 0) <= 8000000
            THEN 'SILVER'
        WHEN NVL(mov.monto_acumulado, 0) <= 15000000
            THEN 'GOLD'
        ELSE 'PLATINUM'
    END AS categorizacion_cliente,

    0 AS puntos

FROM CLIENTE c

LEFT JOIN
    (
        SELECT
            tc.numrun,
            SUM(tr.monto_total_transaccion) AS monto_acumulado
        FROM TARJETA_CLIENTE tc
        JOIN TRANSACCION_TARJETA_CLIENTE tr
          ON tr.nro_tarjeta = tc.nro_tarjeta
        WHERE tr.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
          AND tr.fecha_transaccion < TRUNC(SYSDATE, 'YYYY')
        GROUP BY tc.numrun
    ) mov
  ON mov.numrun = c.numrun

WHERE c.fecha_inscripcion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -120)
  AND c.fecha_inscripcion < TRUNC(SYSDATE, 'YYYY')
  AND EXISTS
      (
          SELECT 1
          FROM TARJETA_CLIENTE tc2
          WHERE tc2.numrun = c.numrun
      );

COMMIT;

PROMPT
PROMPT Verificacion del Caso 2: resumen ordenado por nombre del cliente.

SELECT
    run_cliente AS "RUN Cliente",
    nombre_cliente AS "Nombre Cliente",
    monto_compras_avances AS "Monto Compras Avances",
    categorizacion_cliente AS "Categorizacion Cliente",
    puntos AS "Puntos"
FROM RESUMEN_COMPRA_AVANCE_PUNTOS
ORDER BY nombre_cliente ASC;

PROMPT
PROMPT ================================================================
PROMPT CASO 3: CALCULO DE PUNTOS
PROMPT ================================================================

/*
Se actualizan los puntos solamente para clientes que:
  a) Tienen una categoría distinta de SIN CATEGORIA.
  b) Poseen al menos una tarjeta con cupo_compra >= 1.000.000.

El monto se obtiene mediante una subconsulta correlacionada en SET.
Se suman los montos totales de las operaciones realizadas con todas las
tarjetas del cliente durante el año calendario anterior.

Por cada $10.000 acumulados se asignan 250 puntos.
El resultado se redondea al entero más cercano.
*/

UPDATE RESUMEN_COMPRA_AVANCE_PUNTOS r
SET puntos =
    (
        SELECT ROUND(NVL(SUM(tr.monto_total_transaccion), 0) * 250 / 10000)
        FROM CLIENTE c
        JOIN TARJETA_CLIENTE tc
          ON tc.numrun = c.numrun
        JOIN TRANSACCION_TARJETA_CLIENTE tr
          ON tr.nro_tarjeta = tc.nro_tarjeta
        WHERE TO_CHAR(c.numrun, 'FM99G999G999G990',
                      'NLS_NUMERIC_CHARACTERS='',.''') || '-' ||
              LOWER(c.dvrun) = r.run_cliente
          AND tr.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
          AND tr.fecha_transaccion < TRUNC(SYSDATE, 'YYYY')
    )
WHERE r.categorizacion_cliente <> 'SIN CATEGORIA'
  AND EXISTS
      (
          SELECT 1
          FROM CLIENTE c2
          JOIN TARJETA_CLIENTE tc2
            ON tc2.numrun = c2.numrun
          WHERE TO_CHAR(c2.numrun, 'FM99G999G999G990',
                        'NLS_NUMERIC_CHARACTERS='',.''') || '-' ||
                LOWER(c2.dvrun) = r.run_cliente
            AND tc2.cupo_compra >= 1000000
      );

COMMIT;

PROMPT
PROMPT Verificacion del Caso 3: puntos actualizados.

SELECT
    run_cliente AS "RUN Cliente",
    nombre_cliente AS "Nombre Cliente",
    monto_compras_avances AS "Monto Compras Avances",
    categorizacion_cliente AS "Categorizacion Cliente",
    puntos AS "Puntos"
FROM RESUMEN_COMPRA_AVANCE_PUNTOS
ORDER BY nombre_cliente ASC;

UNDEFINE MIN_TRANSACCIONES
