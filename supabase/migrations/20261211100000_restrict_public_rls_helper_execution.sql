-- Restrict RPC execution for internal SECURITY DEFINER helpers.
-- The super-admin helper remains executable by authenticated users because it
-- is referenced by user_roles RLS policies. The event-trigger helper is not
-- intended to be exposed as an RPC.
REVOKE EXECUTE ON FUNCTION public.is_sixer_super_admin() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.is_sixer_super_admin() FROM anon;
GRANT EXECUTE ON FUNCTION public.is_sixer_super_admin() TO authenticated;

REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM anon;
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM authenticated;
