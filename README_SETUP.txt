CRISPY CHICKEN — FIXED WEBSITE PACKAGE

FILES
- index.html: customer menu, cart, checkout and tracking.
- admin.html: separate staff login/dashboard, menu editor, offers and image uploads.
- menu-config.json: empty fallback; published settings are stored in Supabase.
- supabase_setup.sql: orders schema, RLS, shared menu configuration and photo bucket policies.

BEFORE UPLOAD
1. In BOTH HTML files replace [Supabase publishable key already inserted in index.html and admin.html] with the public anon/publishable key from Supabase API settings. The key must match the project URL. Never use service_role or sb_secret.
2. Project URL is set to https://fqekkciiqjjqleaymqer.supabase.co from the Crispy Chicken project details previously supplied. Confirm it is still the active project.
3. Run supabase_setup.sql in that Supabase project's SQL Editor. It adds status_history, eta, reason, menu_config and storage policies. It recreates orders policies so public users can INSERT only the customer/order fields, while admins can SELECT and update only status/history/ETA/reason fields.
4. Confirm the staff Auth user's app_metadata.role is admin. The dashboard verifies this claim directly; it does not call a missing is_admin RPC.
5. Upload all four files to the root of the CRISPY-CHICKEN GitHub repository. Customer: https://ahmedkenawy991-cell.github.io/CRISPY-CHICKEN/ ; staff: https://ahmedkenawy991-cell.github.io/CRISPY-CHICKEN/admin.html

FIXES
- Corrected the unrelated CCM URL and mismatched Supabase URL.
- Customer order insert now matches public.orders direct columns.
- Checkout waits for successful DB save before clearing the cart or opening WhatsApp.
- Admin verifies app_metadata.role=admin and reads/updates the same orders schema.
- Added status history, ETA/reason columns, shared menu_config and menu image Storage policies.
- WhatsApp tracking text uses the approved Arabic sentence on one line and URL on the next.

IMPORTANT LIMITATIONS
- The anon/publishable key is intentionally a placeholder. The site cannot connect until you insert the correct public key in BOTH files.
- Client-side totals can be manipulated; production pricing should be recalculated in a trusted Supabase Edge Function with rate limiting/bot protection.
- Tracking URL uses Base64URL, not encryption/signature. It includes no phone/address, but its displayed status can be edited. Secure tracking requires opaque tokens resolved server-side.
- WhatsApp pre-fills the message; the customer/staff must press Send.
- Test a small order, admin status update, menu publish and image upload before treating the site as live.


KEY STATUS: The supplied sb_publishable_ key has been inserted into index.html and admin.html. It is a browser-safe publishable key; never use service_role or sb_secret keys in these files.
