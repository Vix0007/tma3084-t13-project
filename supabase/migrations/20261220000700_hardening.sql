-- Security Advisor clean-up (20/12/2026). Postgres lets PUBLIC execute every new function, so close the ones
-- that the app never calls directly. The app-facing functions stay callable and check the caller's role inside.

-- Trigger functions: only ever run by their triggers.
revoke execute on function public.handle_new_user(), public.on_document_reviewed(),
  public.set_booking_ref(), public.check_group_fits_van(), public.check_income_booking_completed()
  from public, anon, authenticated;

-- Internal helpers: called inside other SECURITY DEFINER functions (which run as the owner), never by the app.
revoke execute on function public.confirm_if_ready(uuid), public.require_admin()
  from public, anon, authenticated;

-- Used by RLS policies and views for signed-in users only.
revoke execute on function public.app_role(), public.current_driver_id() from public, anon;
grant execute on function public.app_role(), public.current_driver_id() to authenticated;
