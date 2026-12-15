# my-ai-app-maker
AI App Maker – Create custom mobile-friendly apps using AI from simple text instructions.


## Public Product Roadmap

APPORA AI includes a public roadmap section and an admin-only roadmap manager.

### Supabase setup

1. Open the Supabase project used by APPORA AI.
2. Run `supabase/migrations/004_public_product_roadmap.sql` in the Supabase SQL Editor.
3. The migration creates the `product_roadmap` table, enables Row Level Security, permits public read access only to published items, and restricts create/update/delete operations to the APPORA admin account using the existing `is_appora_admin()` database function.
4. Sign in to APPORA AI with the configured admin account and use **Manage Public Roadmap** in the Admin Dashboard to edit, publish, unpublish, or delete roadmap entries.

### Status policy

- **Live**: only for a feature that is implemented and verified for customers.
- **In Development**: implementation is underway or requires deployment/end-to-end verification.
- **Planned**: intended work that has not started.
- **Future**: longer-term direction with no delivery commitment.

The roadmap is informational. Planned and Future entries are not promises or currently available features.
