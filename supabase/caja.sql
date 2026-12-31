-- Finanzas Casimiro: tablas de la pestaña Caja (diciembre 2026)
-- Pegar entero en Supabase > SQL Editor > New query, y tocar "Run". Se puede correr más de una vez.
-- No toca la tabla movimientos ni la de miembros.

-- Cuentas donde está la plata (banco, Cocos, cuenta sueldo, efectivo)
create table if not exists public.cuentas (
  id      text primary key,
  nombre  text not null,
  rol     text not null default '',          -- banco, reserva, sueldo, efectivo u otra
  orden   int  not null default 0,
  activa  boolean not null default true,
  creado  timestamptz not null default now()
);

-- Saldo de cada cuenta, separado por bolsillo (n = Casimiro, p = Patri). Vale el último cargado.
create table if not exists public.saldos (
  id          text primary key,
  cuenta      text not null references public.cuentas(id) on delete cascade,
  libro       text not null check (libro in ('n', 'p')),
  monto       numeric(14, 2) not null,
  fecha       date not null default current_date,
  nota        text not null default '',
  creado_por  uuid default auth.uid(),
  creado      timestamptz not null default now()
);
create index if not exists saldos_cuenta_idx on public.saldos (cuenta, libro, fecha desc);

-- Gastos e ingresos fijos: alquiler, sueldos, tarjetas, servicios...
create table if not exists public.programados (
  id          text primary key,
  libro       text not null check (libro in ('n', 'p')),
  tipo        text not null check (tipo in ('sale', 'entra')),
  nombre      text not null,
  monto       numeric(14, 2) not null default 0,
  frecuencia  text not null default 'mensual' check (frecuencia in ('mensual', 'semanal', 'bimestral', 'unico')),
  dia         int  not null default 1,         -- día del mes; en semanal 0 = lunes ... 6 = domingo
  fecha       date,                            -- en "una vez" y "cada 2 meses": la próxima fecha
  cuenta      text not null default '',
  nota        text not null default '',        -- estimado, confirmar o debito
  activo      boolean not null default true,
  revisado    boolean not null default true,   -- false = precargado, falta que lo revisen
  desde       date not null default current_date,
  hasta       date,
  creado_por  uuid default auth.uid(),
  creado      timestamptz not null default now(),
  actualizado timestamptz not null default now()
);

-- Cuáles ya se pagaron o cobraron (id = programado|fecha)
create table if not exists public.programados_hechos (
  id          text primary key,
  programado  text not null references public.programados(id) on delete cascade,
  fecha       date not null,
  monto       numeric(14, 2),
  movimiento  text not null default '',        -- el movimiento que se anotó en la libreta
  creado_por  uuid default auth.uid(),
  creado      timestamptz not null default now()
);
create index if not exists programados_hechos_fecha_idx on public.programados_hechos (fecha);

drop trigger if exists programados_actualizado on public.programados;
create trigger programados_actualizado
  before update on public.programados
  for each row execute function public.marcar_actualizado();

-- Mismo acceso que movimientos: solo quienes están en la tabla miembros
do $$
declare t text;
begin
  foreach t in array array['cuentas', 'saldos', 'programados', 'programados_hechos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "miembros leen" on public.%I', t);
    execute format('drop policy if exists "miembros agregan" on public.%I', t);
    execute format('drop policy if exists "miembros cambian" on public.%I', t);
    execute format('drop policy if exists "miembros borran" on public.%I', t);
    execute format('create policy "miembros leen" on public.%I for select to authenticated using (public.es_miembro())', t);
    execute format('create policy "miembros agregan" on public.%I for insert to authenticated with check (public.es_miembro())', t);
    execute format('create policy "miembros cambian" on public.%I for update to authenticated using (public.es_miembro()) with check (public.es_miembro())', t);
    execute format('create policy "miembros borran" on public.%I for delete to authenticated using (public.es_miembro())', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('revoke all on public.%I from anon', t);
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when others then null;
    end;
  end loop;
end $$;

-- Cuentas de arranque (se pueden cambiar desde la página, en Ajustes de la Caja)
insert into public.cuentas (id, nombre, rol, orden) values
  ('nacion',   'Banco Nación',         'banco',    1),
  ('cocos',    'Cocos',                'reserva',  2),
  ('sueldo',   'Cuenta sueldo',        'sueldo',   3),
  ('efectivo', 'Efectivo en el local', 'efectivo', 4)
on conflict (id) do nothing;
