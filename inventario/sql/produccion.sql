-- ============================================================
--  Pantalla Producción (admin y gerencia) y productos terminados
--  de una pieza en la pestaña Stock.
--  Pegar entero en el SQL Editor de Supabase, DESPUÉS de
--  planta_pedidos_alta.sql (usa rol_actual()). Se puede volver a
--  correr.
--
--  Supone composicion(producto, producto_terminado, cantidad) y
--  productos_terminados(codigo, descripcion).
-- ============================================================


-- ---------- PIEZAS DE VARIOS PRODUCTOS TERMINADOS ----------
-- Una fila por pieza, aunque se use en varios de los productos
-- terminados elegidos: "usos" dice en cuáles y cuántas lleva cada uno.
-- Ordenadas por tipo (COR, SE, ACC, MP) y código. El stock sale de la
-- vista stock (una pieza sin movimientos tiene 0).
-- SECURITY DEFINER para no depender de qué dejan leer las policies de
-- composicion; el chequeo de rol de adentro decide quién la usa.
create or replace function piezas_de_terminados(p_terminados text[])
returns table (codigo text, descripcion text, tipo text, etapa text, posicion text,
               stock bigint, activo boolean, usos jsonb)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if coalesce(rol_actual(), '') not in ('admin', 'gerencia') then
    raise exception 'Solo administración y gerencia ven la pantalla de producción'
      using errcode = 'insufficient_privilege';
  end if;
  if p_terminados is null or cardinality(p_terminados) = 0 then
    return;
  end if;
  if cardinality(p_terminados) > 100 then
    raise exception 'Elegí hasta 100 productos terminados a la vez';
  end if;

  return query
    select p.codigo::text, p.descripcion::text, p.tipo::text, p.etapa::text, p.posicion::text,
           coalesce(s.stock, 0)::bigint,
           p.activo,
           jsonb_agg(jsonb_build_object(
             'producto_terminado', c.producto_terminado,
             'descripcion',        pt.descripcion,
             'cantidad',           c.cantidad)
             order by c.producto_terminado)
    from composicion c
    join productos p              on p.codigo  = c.producto
    left join stock s             on s.codigo  = p.codigo
    left join productos_terminados pt on pt.codigo = c.producto_terminado
    where c.producto_terminado = any (p_terminados)
    group by p.codigo, p.descripcion, p.tipo, p.etapa, p.posicion, s.stock, p.activo
    order by coalesce(array_position(array['COR', 'SE', 'ACC', 'MP'], p.tipo::text), 99), p.codigo;
end;
$$;

revoke execute on function piezas_de_terminados(text[]) from public, anon;
grant  execute on function piezas_de_terminados(text[]) to authenticated;


-- ---------- PRODUCTOS TERMINADOS DE UNA PIEZA ----------
-- Para la pestaña Stock: en qué productos terminados se usa una pieza.
-- La ve cualquier usuario con rol (planta, admin, gerencia).
create or replace function terminados_de_pieza(p_codigo text)
returns table (producto_terminado text, descripcion text, cantidad integer)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if rol_actual() is null then
    raise exception 'Hace falta un usuario con rol para ver esto'
      using errcode = 'insufficient_privilege';
  end if;

  return query
    select c.producto_terminado::text, pt.descripcion::text, c.cantidad::integer
    from composicion c
    left join productos_terminados pt on pt.codigo = c.producto_terminado
    where c.producto = p_codigo
    order by c.producto_terminado;
end;
$$;

revoke execute on function terminados_de_pieza(text) from public, anon;
grant  execute on function terminados_de_pieza(text) to authenticated;


-- ---------- BUSCADOR DE PRODUCTOS TERMINADOS PARA GERENCIA ----------
-- La pantalla busca en productos_terminados. Si esa tabla tiene RLS
-- activada, esta policy deja leerla a admin y gerencia (las policies
-- se suman: no le quita nada a ninguna que ya exista). Si no tiene RLS,
-- no cambia nada.
drop policy if exists productos_terminados_leer_gerencia on productos_terminados;
create policy productos_terminados_leer_gerencia on productos_terminados
  for select to authenticated
  using (rol_actual() in ('admin', 'gerencia'));
grant select on productos_terminados to authenticated;


-- Para buscar rápido las piezas de un producto terminado.
create index if not exists composicion_por_terminado on composicion (producto_terminado);
create index if not exists composicion_por_pieza on composicion (producto);
