# APPORA AI – AI App Builder for Small Businesses in India

**APPORA AI** is an AI-powered app maker that helps small businesses, shop owners, service providers, and creators build mobile-friendly apps from simple text instructions—without needing to write code.

🌐 **Try APPORA AI:** https://appora-ai-appmaker.streamlit.app/

## What you can build with APPORA AI

- Business apps for shops and local services
- Mobile-friendly app interfaces generated from an idea or prompt
- Apps with online, account-based cloud data support
- Branded Android APK builds for supported customer apps

APPORA AI is being developed with a focus on practical tools for Indian small businesses, including shops, bookings, orders, and customer-facing services. Feature availability can vary by app and release; see the product itself for current capabilities.

## Who is APPORA AI for?

- Small shop and business owners
- Local service providers
- Creators and entrepreneurs
- People who want to turn an app idea into a working mobile-friendly app

## About this project

APPORA AI – AI App Maker is built to make app creation more accessible. Describe the app you want, use the generated result as a starting point, and continue improving it for your business needs.

**Website:** https://appora-ai-appmaker.streamlit.app/  
**Source code:** https://github.com/apporaai/appora-ai

---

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
