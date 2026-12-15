# APPORA AI App-Isolation Read-Only Audit

Date: 2026-12-15  
Target: existing Supabase project (read-only inspection only)

## Scope and safety

This audit queried PostgreSQL catalogs only. It did not insert, update, or delete rows; create or alter tables; change policies or grants; modify Auth settings; or access customer row contents. No production configuration was changed.

## Current RLS and grants

| Table | RLS enabled | RLS forced | anon SELECT | authenticated SELECT | authenticated INSERT | authenticated UPDATE | authenticated DELETE |
|---|---:|---:|---:|---:|---:|---:|---:|
| appora_app_data | Yes | No | No | Yes | Yes | Yes | Yes |
| customer_profiles | Yes | No | No | Yes | No | Yes | No |
| user_apps | Yes | No | No | Yes | Yes | Yes | Yes |

## Current app-data policies

The four authenticated policies on `public.appora_app_data` use only `auth.uid() = user_id`:
- SELECT: own user_id
- INSERT: own user_id
- UPDATE: own user_id in both USING and WITH CHECK
- DELETE: own user_id

They do not check a trusted membership relation for the exact `app_id`. Therefore, this audit does not establish App A/App B isolation. A browser-side `app_id` filter is not sufficient.

## What this proves—and does not prove

Proved:
- RLS is enabled on all three inspected public tables.
- The anon role has no SELECT grant on these tables.
- Authenticated users have the listed table-level privileges, with row access then governed by RLS.
- App-data RLS currently has no app-membership predicate.

Not proved:
- That one generated app's token is denied access to another app's records.
- That same-email, different-password registration works across generated apps.
- That password resets are isolated by app.
- That the proposed membership model works; the membership table and trusted provisioning flow do not yet exist.
- That table owners or service-role code cannot bypass RLS; privileged server paths need separate review.

## Required next test

Do not use production customer accounts or production SQL for a simulated cross-app test. Build a disposable test environment with two test apps and two test identities. Once a trusted membership table and verified identity mapping exist there, test SELECT/INSERT/UPDATE/DELETE across App A and App B, including forged `app_id` attempts, then verify password reset independence and builder-login compatibility.

## Status

NO-GO for production rollout. This is an audit record and test plan only; no production changes were made.
