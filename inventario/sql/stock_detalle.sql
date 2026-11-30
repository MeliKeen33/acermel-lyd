-- ============================================================
--  Vista stock_detalle: el stock de cada producto con su tipo,
--  etapa, origen y fecha del último movimiento, para filtrar,
--  mostrar y exportar en la pestaña Stock.
--  Pegar entero en el SQL Editor de Supabase. Se puede volver a
--  correr.
--
--  Por qué una vista nueva y no cambiar stock: no toca la
--  definición de stock (que sigue siendo la única fuente del
--  saldo, calculado desde movimientos) y solo usa columnas que
--  stock ya tiene. No guarda ningún número: es otra vista.
--
--  security_invoker: se lee con los permisos de quien consulta,
--  así que las policies de RLS de productos y movimientos siguen
--  aplicando.
--
--  ultimo_movimiento usa fecha (cuándo pasó en planta), no
--  registrado (cuándo se cargó), igual que todo lo que es saldo.
--
--  Las columnas nuevas van al final: create or replace view solo
--  deja agregar columnas después de las que ya existen.
--
--  terminados: cuántos productos terminados usan la pieza, según
--  composicion. 0 = todavía no se cargó la relación.
-- ============================================================

-- ---------- CUÁNTOS PRODUCTOS TERMINADOS USAN UNA PIEZA ----------
-- La lee la vista de abajo, en la misma consulta del listado.
-- SECURITY DEFINER: cuenta en composicion sin depender de lo que sus
-- policies dejen leer a cada rol. Si no, para un rol sin permiso la
-- cuenta daría 0 y la pieza se vería "sin asociar" sin serlo.
-- Requiere planta_pedidos_alta.sql (rol_actual) y la tabla composicion.
create or replace function cantidad_terminados(p_codigo text)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select case when rol_actual() is null then null
              else (select count(*)::integer from composicion c where c.producto = p_codigo)
         end;
$$;

revoke execute on function cantidad_terminados(text) from public, anon;
grant  execute on function cantidad_terminados(text) to authenticated;

create index if not exists composicion_por_pieza on composicion (producto);


-- ---------- VISTA ----------
create or replace view stock_detalle
with (security_invoker = true)
as
select s.codigo,
       s.descripcion,
       s.stock,
       s.posicion,
       p.tipo,
       p.etapa,
       p.origen,
       (select max(m.fecha) from movimientos m where m.producto = s.codigo) as ultimo_movimiento,
       cantidad_terminados(s.codigo) as terminados
from stock s
join productos p on p.codigo = s.codigo;

revoke all on stock_detalle from anon;
grant select on stock_detalle to authenticated;
