-- ============================================================
--  Pantalla Resumen (admin y gerencia).
--  Pegar entero en el SQL Editor de Supabase, DESPUÉS de
--  planta_pedidos_alta.sql (usa rol_actual()). Se puede volver a
--  correr.
--
--  Todo se calcula en la base: los cuatro números, las listas (que la
--  pantalla pide de a páginas) y la actividad por día.
-- ============================================================


-- ---------- VISTA: un renglón por producto ----------
-- Parte de productos (no de stock) para incluir los que nunca tuvieron
-- movimientos: su stock es 0. Stock y último movimiento salen de los
-- movimientos, como siempre: no se guarda ningún número.
-- security_invoker: se lee con los permisos de quien consulta.
create or replace view resumen_productos
with (security_invoker = true)
as
select p.codigo,
       p.descripcion,
       p.posicion,
       p.tipo,
       p.activo,
       coalesce(s.stock, 0) as stock,
       (select max(m.fecha) from movimientos m where m.producto = p.codigo) as ultimo_movimiento
from productos p
left join stock s on s.codigo = p.codigo;

revoke all on resumen_productos from anon;
grant select on resumen_productos to authenticated;


-- ---------- LOS CUATRO NÚMEROS ----------
-- Una sola consulta, así los cuatro son de un mismo momento.
--   activos:        productos activos
--   en_cero:        activos con stock 0
--   negativos:      con stock menor a 0 (activos o no: es un error igual)
--   movimientos_7d: movimientos registrados (cargados) hoy y los 6 días
--                   anteriores, en hora de Argentina
create or replace function resumen_indicadores()
returns table (activos bigint, en_cero bigint, negativos bigint, movimientos_7d bigint)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if coalesce(rol_actual(), '') not in ('admin', 'gerencia') then
    raise exception 'Solo administración y gerencia ven el resumen'
      using errcode = 'insufficient_privilege';
  end if;

  return query
    select
      count(*) filter (where r.activo),
      count(*) filter (where r.activo and r.stock = 0),
      count(*) filter (where r.stock < 0),
      (select count(*) from movimientos m
        where m.registrado >= ((now() at time zone 'America/Argentina/Buenos_Aires')::date - 6)
                              at time zone 'America/Argentina/Buenos_Aires')
    from resumen_productos r;
end;
$$;

revoke execute on function resumen_indicadores() from public, anon;
grant  execute on function resumen_indicadores() to authenticated;


-- ---------- ACTIVIDAD POR DÍA ----------
-- Cuántos movimientos se registraron (cargaron) cada día, hoy y los
-- p_dias - 1 anteriores. Devuelve todos los días, también los que
-- quedaron en 0: un día vacío es justamente lo que se quiere ver.
create or replace function resumen_actividad(p_dias integer default 7)
returns table (dia date, registros bigint)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy date := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
begin
  if coalesce(rol_actual(), '') not in ('admin', 'gerencia') then
    raise exception 'Solo administración y gerencia ven el resumen'
      using errcode = 'insufficient_privilege';
  end if;
  if p_dias is null or p_dias not between 1 and 366 then
    raise exception 'p_dias tiene que estar entre 1 y 366';
  end if;

  return query
    select d::date,
           count(m.id)
    from generate_series(v_hoy - (p_dias - 1), v_hoy, interval '1 day') as d
    left join movimientos m
      on (m.registrado at time zone 'America/Argentina/Buenos_Aires')::date = d::date
    group by d
    order by d desc;
end;
$$;

revoke execute on function resumen_actividad(integer) from public, anon;
grant  execute on function resumen_actividad(integer) to authenticated;


-- Para que contar lo registrado en los últimos días no recorra todo el libro.
create index if not exists movimientos_por_registrado on movimientos (registrado);
