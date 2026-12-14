
import streamlit as st
import google.genai as genai
import streamlit.components.v1 as components
from supabase import create_client
import re
from datetime import datetime, timezone
from collections import Counter

ADMIN_EMAIL = "mahenderdeshwalia@gmail.com"

st.set_page_config(
    page_title="APPORA AI - AI App Maker",
    page_icon="🚀",
    layout="centered"
)

# -------------------------------
# SUPABASE CONNECTION
# -------------------------------

try:
    supabase = create_client(
        st.secrets["SUPABASE_URL"],
        st.secrets["SUPABASE_PUBLISHABLE_KEY"]
    )
except Exception:
    st.error("Supabase connection nahi ho paaya. Secrets check karein.")
    st.stop()

# -------------------------------
# SESSION STATE
# -------------------------------

if "access_token" not in st.session_state:
    st.session_state.access_token = None

if "refresh_token" not in st.session_state:
    st.session_state.refresh_token = None

if "my_apps" not in st.session_state:
    st.session_state.my_apps = []

if "generated_html" not in st.session_state:
    st.session_state.generated_html = ""

if "generated_app_name" not in st.session_state:
    st.session_state.generated_app_name = ""

if "generated_app_idea" not in st.session_state:
    st.session_state.generated_app_idea = ""

if "selected_app_id" not in st.session_state:
    st.session_state.selected_app_id = None

# Restore login session
if st.session_state.access_token and st.session_state.refresh_token:
    try:
        supabase.auth.set_session(
            st.session_state.access_token,
            st.session_state.refresh_token
        )
    except Exception:
        st.session_state.access_token = None
        st.session_state.refresh_token = None

# -------------------------------
# PROFESSIONAL APPORA DESIGN
# -------------------------------

st.markdown("""
<style>

.stApp {
    background: linear-gradient(135deg,#071329,#101b3c);
    color: white;
}

header,
#MainMenu,
footer,
.stDeployButton {
    display: none !important;
    visibility: hidden !important;
}

[data-testid="stToolbar"],
[data-testid="stFooter"],
[data-testid="stDecoration"],
[data-testid="stAppDeployButton"] {
    display: none !important;
    visibility: hidden !important;
}

.main .block-container {
    max-width: 900px;
    padding-top: 1.5rem;
    padding-bottom: 2rem;
}

.brand {
    text-align: center;
    padding: 20px 5px;
}

.brand h1 {
    font-size: 44px;
    font-weight: 900;
    color: white;
    margin-bottom: 5px;
}

.brand span {
    background: linear-gradient(90deg,#00d4ff,#a855f7);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
}

.tagline {
    color: #b8c8e8;
    font-size: 17px;
}

.panel {
    background: #142344;
    border: 1px solid #29436e;
    border-radius: 18px;
    padding: 20px;
    margin: 15px 0;
}

.stTextInput label,
.stTextArea label {
    color: white !important;
}

.stTextInput input,
.stTextArea textarea {
    background: #0b1730 !important;
    color: white !important;
    border: 1px solid #38527c !important;
    border-radius: 10px !important;
}

.stButton button,
.stDownloadButton button {
    background: linear-gradient(90deg,#087cff,#9333ea);
    color: white;
    border: none;
    border-radius: 12px;
    font-weight: bold;
    width: 100%;
    padding: 10px;
}

.stTabs [data-baseweb="tab"] {
    color: white;
}

.footer {
    text-align: center;
    color: #8da4c8;
    padding: 25px;
    font-size: 13px;
}

</style>
""", unsafe_allow_html=True)

# -------------------------------
# BRAND HEADER
# -------------------------------

st.markdown("""
<div class="brand">
    <h1>🚀 APPORA <span>AI</span></h1>
    <div class="tagline">AI App Maker</div>
    <p style="color:white;font-size:18px;">
        Build Your Ideas. Create Your Apps.
    </p>
</div>
""", unsafe_allow_html=True)

# -------------------------------
# LOGIN AND SIGNUP
# -------------------------------

if not st.session_state.access_token:

    st.markdown("""
    <div class="panel">
        <h3 style="color:#48cfff;">
            Welcome to APPORA AI!
        </h3>
        <p style="color:#c5d4ef;">
            Apna account banayein aur AI se apps banana shuru karein.
        </p>
    </div>
    """, unsafe_allow_html=True)

    login_tab, signup_tab = st.tabs([
        "🔐 Login",
        "✨ Create Account"
    ])

    # LOGIN
    with login_tab:

        st.markdown("### Welcome Back")

        email = st.text_input(
            "Email Address",
            key="login_email",
            placeholder="Enter your Gmail"
        )

        password = st.text_input(
            "Password",
            type="password",
            key="login_password"
        )

        if st.button("Login", key="login_btn"):

            if not email.strip() or not password:
                st.warning("Email aur password bharein.")

            else:
                try:
                    response = supabase.auth.sign_in_with_password({
                        "email": email.strip(),
                        "password": password
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.success("Login successful!")
                        st.rerun()

                    else:
                        st.error("Login session nahi mila.")

                except Exception as e:
                    st.error(f"Login error: {e}")

    # SIGNUP
    with signup_tab:

        st.markdown("### Create Your Account")

        new_name = st.text_input(
            "Your Name",
            key="signup_name",
            placeholder="Enter your name"
        )

        new_email = st.text_input(
            "Your Email Address",
            key="signup_email",
            placeholder="Enter your Gmail"
        )

        new_phone = st.text_input(
            "Mobile Number (Optional)",
            key="signup_phone",
            placeholder="Enter your mobile number"
        )

        new_password = st.text_input(
            "Create Password",
            type="password",
            key="signup_password"
        )

        confirm_password = st.text_input(
            "Confirm Password",
            type="password",
            key="confirm_password"
        )

        if st.button("Create My Account", key="signup_btn"):

            if not new_name.strip() or not new_email.strip() or not new_password:
                st.warning("Naam, email aur password bharein.")

            elif len(new_password) < 6:
                st.warning("Password kam se kam 6 characters ka hona chahiye.")

            elif new_password != confirm_password:
                st.warning("Dono passwords match nahi kar rahe.")

            else:
                try:
                    response = supabase.auth.sign_up({
                        "email": new_email.strip(),
                        "password": new_password,
                        "options": {
                            "data": {
                                "full_name": new_name.strip(),
                                "phone": new_phone.strip()
                            }
                        }
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.success("Account successfully ban gaya!")
                        st.rerun()

                    else:
                        st.success(
                            "Account request successful! "
                            "Apni Gmail inbox mein confirmation link check karein. "
                            "Confirmation ke baad Login karein."
                        )

                except Exception as e:
                    st.error(f"Signup error: {e}")

# -------------------------------
# CUSTOMER DASHBOARD
# -------------------------------

else:

    # CURRENT USER DETAILS
    try:
        user_response = supabase.auth.get_user()
        current_user = user_response.user

        if not current_user:
            st.error("Login session verify nahi ho paaya.")
            st.stop()

        current_user_id = current_user.id
        current_user_email = (current_user.email or "").lower()

        is_admin = current_user_email == ADMIN_EMAIL.lower()

        # Load this user's saved apps from Supabase on every app rerun.
        saved_apps_response = (
            supabase.table("user_apps")
            .select("id,app_name,app_idea,html_content,created_at,updated_at")
            .eq("user_id", current_user_id)
            .order("updated_at", desc=True)
            .execute()
        )
        st.session_state.my_apps = saved_apps_response.data or []

    except Exception as e:
        st.error(f"User verification / My Apps loading error: {e}")
        st.stop()

    st.markdown("""
    <div class="panel">
        <h2 style="color:#48cfff;">
            🎉 APPORA AI Dashboard
        </h2>
        <p style="color:#c5d4ef;">
            Welcome! Ab apne ideas ko apps mein badaliye.
        </p>
    </div>
    """, unsafe_allow_html=True)

    if st.button("🚪 Logout"):

        try:
            supabase.auth.sign_out()
        except Exception:
            pass

        st.session_state.access_token = None
        st.session_state.refresh_token = None
        st.session_state.my_apps = []
        st.session_state.generated_html = ""
        st.session_state.generated_app_name = ""
        st.session_state.generated_app_idea = ""
        st.session_state.selected_app_id = None

        st.rerun()

    st.divider()

    st.markdown("### 🛠️ Create Your App")

    app_name = st.text_input(
        "Apne App ka naam likhein",
        placeholder="Example: My Shop Manager"
    )

    idea = st.text_area(
        "Kaisa app banana hai? Apni zaroorat likhein",
        placeholder="Example: Mujhe shop management app chahiye...",
        height=150
    )

    # GENERATE APP
    if st.button("🚀 Generate My App"):

        if not app_name.strip() or not idea.strip():
            st.warning("App ka naam aur zaroorat dono likhein.")
        else:
            try:
                api_key = st.secrets["GEMINI_API_KEY"]
                with st.spinner("APPORA AI aapka app bana raha hai..."):
                    client = genai.Client(api_key=api_key)
                    prompt = f"""
You are APPORA AI, an expert web app developer.
Create a complete, self-contained, mobile-friendly web application.

App name: {app_name}
User requirements:
{idea}

Rules:
- Return one complete HTML document only.
- Include all CSS and JavaScript inside the HTML file.
- Every visible button and form must have a real working action.
- Do not use placeholder buttons or unfinished TODO features.
- Do not rely on local server files or paid services.
- Use browser localStorage for data that should persist on this device.
- Make the layout responsive and touch-friendly.
- Start with <!DOCTYPE html> and end with </html>.
"""
                    response = client.models.generate_content(
                        model="gemini-3.8-flash",
                        contents=prompt
                    )
                    result = (response.text or "").strip()
                    result = re.sub(r"^\s*```(?:html)?\s*", "", result, flags=re.IGNORECASE)
                    result = re.sub(r"\s*```\s*$", "", result)
                    match = re.search(
                        r"<!DOCTYPE\s+html\b.*?</html\s*>",
                        result,
                        re.IGNORECASE | re.DOTALL
                    )
                    if not match:
                        st.error("AI se poora HTML document nahi mila. Dobara try karein.")
                    else:
                        html = match.group(0).strip()
                        if "<body" not in html.lower() or "</body>" not in html.lower():
                            st.error("HTML adhura lag raha hai, isliye save nahi kiya. Dobara generate karein.")
                        else:
                            # Explicitly request the inserted row back from Supabase.
                            # This confirms that the database accepted and returned the saved app.
                            saved_app = (
                                supabase.table("user_apps")
                                .insert({
                                    "user_id": current_user_id,
                                    "app_name": app_name.strip(),
                                    "app_idea": idea.strip(),
                                    "html_content": html
                                })
                                .select("id,app_name,app_idea,html_content,created_at,updated_at")
                                .execute()
                            )

                            if not saved_app.data:
                                raise RuntimeError(
                                    "Supabase ne app save hone ki confirmation nahi di. "
                                    "Table permissions aur database connection check karna hoga."
                                )

                            saved_row = saved_app.data[0]
                            st.session_state.generated_html = saved_row["html_content"]
                            st.session_state.generated_app_name = saved_row["app_name"]
                            st.session_state.generated_app_idea = saved_row.get("app_idea") or ""
                            st.session_state.selected_app_id = saved_row["id"]

                            # Reload the list from the database so My Apps immediately
                            # reflects the confirmed saved record.
                            refreshed_apps = (
                                supabase.table("user_apps")
                                .select("id,app_name,app_idea,html_content,created_at,updated_at")
                                .eq("user_id", current_user_id)
                                .order("updated_at", desc=True)
                                .execute()
                            )
                            st.session_state.my_apps = refreshed_apps.data or []

                            st.success("🎉 App database mein save ho gayi! My Apps mein mil jayegi.")
                            st.rerun()
            except Exception as e:
                st.error(f"App generate karne mein error: {e}")

    # EDIT GENERATED APP
    if st.session_state.generated_html:
        st.divider()
        st.markdown("### ✏️ Edit Your App")
        edit_request = st.text_area(
            "App mein kya badalna hai?",
            placeholder="Example: Login page add karo, button ka colour badlo, sales report feature jodo...",
            key="appora_edit_request",
            height=100
        )
        if st.button("💾 Apply Changes", key="apply_appora_edit"):
            if not edit_request.strip():
                st.warning("Pehle batayein ki app mein kya change karna hai.")
            else:
                try:
                    api_key = st.secrets["GEMINI_API_KEY"]
                    with st.spinner("APPORA AI aapke changes kar raha hai..."):
                        client = genai.Client(api_key=api_key)
                        edit_prompt = f"""
You are editing an existing web application.
App name: {st.session_state.generated_app_name}
Original requirements: {st.session_state.generated_app_idea}
Requested changes:
{edit_request}

Current complete HTML:
{st.session_state.generated_html}

Return the FULL updated HTML document only, from <!DOCTYPE html> through </html>.
Keep existing working features unless the user explicitly asks to change them.
Keep all CSS and JavaScript inside this single HTML file.
Ensure every visible button and form works.
"""
                        response = client.models.generate_content(
                            model="gemini-3.8-flash",
                            contents=edit_prompt
                        )
                        result = (response.text or "").strip()
                        result = re.sub(r"^\s*```(?:html)?\s*", "", result, flags=re.IGNORECASE)
                        result = re.sub(r"\s*```\s*$", "", result)
                        match = re.search(
                            r"<!DOCTYPE\s+html\b.*?</html\s*>",
                            result,
                            re.IGNORECASE | re.DOTALL
                        )
                        if not match or "<body" not in match.group(0).lower() or "</body>" not in match.group(0).lower():
                            st.error("AI ne poora updated HTML nahi diya. Purana app surakshit hai; dobara try karein.")
                        else:
                            updated_html = match.group(0).strip()
                            if st.session_state.selected_app_id:
                                updated_app = (
                                    supabase.table("user_apps")
                                    .update({
                                        "html_content": updated_html,
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    })
                                    .eq("id", st.session_state.selected_app_id)
                                    .eq("user_id", current_user_id)
                                    .select("id")
                                    .execute()
                                )
                                if not updated_app.data:
                                    raise RuntimeError(
                                        "Badlav screen par hue, lekin latest version database mein save nahi hua. "
                                        "App ko dobara kholkar check karein."
                                    )

                                refreshed_apps = (
                                    supabase.table("user_apps")
                                    .select("id,app_name,app_idea,html_content,created_at,updated_at")
                                    .eq("user_id", current_user_id)
                                    .order("updated_at", desc=True)
                                    .execute()
                                )
                                st.session_state.my_apps = refreshed_apps.data or []

                            st.session_state.generated_html = updated_html
                            st.success("Changes apply ho gaye aur latest version My Apps mein save ho gaya!")
                            st.rerun()
                except Exception as e:
                    st.error(f"Edit karne mein error: {e}")

        st.markdown("### 👀 App Preview")
        components.html(
            st.session_state.generated_html,
            height=700,
            scrolling=True
        )
        safe_name = re.sub(r"[^A-Za-z0-9_-]+", "_", st.session_state.generated_app_name).strip("_") or "APPORA_App"
        st.download_button(
            "📥 Download My App",
            data=st.session_state.generated_html.encode("utf-8"),
            file_name=f"{safe_name}.html",
            mime="text/html",
            key="download_generated_app"
        )

    # MY APPS
    st.divider()

    st.markdown("### 📱 My Apps")

    if st.session_state.my_apps:

        for app in st.session_state.my_apps:
            app_id = app["id"]
            with st.container(border=True):
                st.markdown(f"**📱 {app['app_name']}**")
                st.caption(f"Last updated: {app.get('updated_at', '')}")

                load_col, download_col, delete_col = st.columns(3)

                with load_col:
                    if st.button("📂 Open / Edit", key=f"open_saved_app_{app_id}"):
                        st.session_state.generated_html = app["html_content"]
                        st.session_state.generated_app_name = app["app_name"]
                        st.session_state.generated_app_idea = app.get("app_idea") or ""
                        st.session_state.selected_app_id = app_id
                        st.rerun()

                with download_col:
                    safe_saved_name = re.sub(
                        r"[^A-Za-z0-9_-]+", "_", app["app_name"]
                    ).strip("_") or "APPORA_App"
                    st.download_button(
                        "📥 Download",
                        data=app["html_content"].encode("utf-8"),
                        file_name=f"{safe_saved_name}.html",
                        mime="text/html",
                        key=f"download_saved_app_{app_id}"
                    )

                with delete_col:
                    if st.button("🗑️ Delete", key=f"delete_saved_app_{app_id}"):
                        try:
                            supabase.table("user_apps").delete().eq(
                                "id", app_id
                            ).eq(
                                "user_id", current_user_id
                            ).execute()

                            if st.session_state.selected_app_id == app_id:
                                st.session_state.selected_app_id = None
                                st.session_state.generated_html = ""
                                st.session_state.generated_app_name = ""
                                st.session_state.generated_app_idea = ""

                            st.success("App delete ho gaya.")
                            st.rerun()
                        except Exception as e:
                            st.error(f"App delete error: {e}")

    else:
        st.info("Abhi aapne koi app generate nahi kiya.")

    # -------------------------------
    # SUPPORT CHAT - CUSTOMER
    # -------------------------------

    st.divider()

    st.markdown("### 💬 Support & Feedback")

    st.write(
        "Koi sujhav, shikayat ya problem hai? "
        "Humein yahan message bhejein."
    )

    with st.form("customer_support_form", clear_on_submit=True):

        support_category = st.selectbox(
            "Message Category",
            [
                "Suggestion",
                "Complaint",
                "Technical Problem",
                "Other"
            ]
        )

        support_message = st.text_area(
            "Apna message likhein",
            placeholder="Yahan apna sujhav ya shikayat likhein..."
        )

        send_support = st.form_submit_button(
            "📨 Send Message"
        )

        if send_support:

            if not support_message.strip():
                st.warning("Pehle apna message likhein.")

            else:
                try:
                    supabase.table("support_messages").insert({
                        "user_id": current_user_id,
                        "category": support_category,
                        "message": support_message.strip()
                    }).execute()

                    st.success("Aapka message successfully bhej diya gaya!")

                    st.rerun()

                except Exception as e:
                    st.error(f"Message send error: {e}")

    # -------------------------------
    # CUSTOMER MESSAGE HISTORY
    # -------------------------------

    st.markdown("### 📩 My Support Messages")

    try:
        my_messages = (
            supabase.table("support_messages")
            .select("id,category,message,admin_reply,status,created_at")
            .eq("user_id", current_user_id)
            .order("created_at", desc=True)
            .execute()
        )

        if my_messages.data:

            for msg in my_messages.data:

                with st.container(border=True):

                    st.write("**Category:**", msg["category"])

                    st.write("**Your Message:**")
                    st.write(msg["message"])

                    st.write(
                        "**Status:**",
                        msg.get("status") or "Pending"
                    )

                    if msg.get("admin_reply"):

                        st.success(
                            "APPORA Admin Reply: "
                            + msg["admin_reply"]
                        )

                    else:
                        st.info("Admin ka reply abhi pending hai.")

        else:
            st.info("Abhi koi support message nahi hai.")

    except Exception as e:
        st.error(f"Message history error: {e}")

    # -------------------------------
    # ADMIN INBOX
    # -------------------------------

    if is_admin:

        st.divider()

        st.markdown("## 🛡️ APPORA Admin Dashboard")
        st.write("APPORA AI par register hue customers ki details.")

        try:
            profiles_response = (
                supabase.table("customer_profiles")
                .select("user_id,full_name,email,phone,created_at")
                .order("created_at", desc=True)
                .execute()
            )
            profiles = profiles_response.data or []

            app_owners_response = (
                supabase.table("user_apps")
                .select("user_id")
                .execute()
            )
            app_counts = Counter(
                row["user_id"] for row in (app_owners_response.data or [])
            )

            total_customers = len(profiles)
            total_customer_apps = sum(app_counts.values())
            metric_a, metric_b = st.columns(2)
            metric_a.metric("Total Registrations", total_customers)
            metric_b.metric("Apps Created", total_customer_apps)

            if profiles:
                dashboard_rows = []
                for profile in profiles:
                    dashboard_rows.append({
                        "Name": profile.get("full_name") or "—",
                        "Email": profile.get("email") or "—",
                        "Mobile": profile.get("phone") or "Not provided",
                        "Registration Date": profile.get("created_at") or "—",
                        "Apps Created": app_counts.get(profile["user_id"], 0)
                    })
                st.dataframe(dashboard_rows, use_container_width=True, hide_index=True)
            else:
                st.info("Abhi koi customer registration record nahi mila.")

            st.caption("Customer passwords kabhi dashboard mein store ya display nahi kiye jaate.")

        except Exception as e:
            st.error(f"Admin Dashboard load error: {e}")

        st.divider()
        st.markdown("## 🛡️ APPORA Admin Inbox")

        st.write("Customers ke sujhav aur shikayatein yahan dekhein.")

        try:

            admin_messages = (
                supabase.table("support_messages")
                .select(
                    "id,user_id,category,message,"
                    "admin_reply,status,created_at"
                )
                .order("created_at", desc=True)
                .execute()
            )

            if admin_messages.data:

                st.success(
                    f"Total Messages: {len(admin_messages.data)}"
                )

                for msg in admin_messages.data:

                    with st.container(border=True):

                        st.markdown(
                            f"### Message #{msg['id']}"
                        )

                        st.write(
                            "**Customer ID:**",
                            msg["user_id"]
                        )

                        st.write(
                            "**Category:**",
                            msg["category"]
                        )

                        st.write("**Customer Message:**")
                        st.write(msg["message"])

                        st.write(
                            "**Current Status:**",
                            msg.get("status") or "Pending"
                        )

                        with st.form(
                            f"admin_reply_form_{msg['id']}"
                        ):

                            reply = st.text_area(
                                "Admin Reply",
                                value=msg.get("admin_reply") or "",
                                key=f"admin_reply_{msg['id']}"
                            )

                            status_options = [
                                "Pending",
                                "In Progress",
                                "Solved"
                            ]

                            current_status = (
                                msg.get("status") or "Pending"
                            )

                            if current_status not in status_options:
                                status_options.insert(
                                    0,
                                    current_status
                                )

                            selected_status = st.selectbox(
                                "Update Status",
                                status_options,
                                index=status_options.index(
                                    current_status
                                ),
                                key=f"admin_status_{msg['id']}"
                            )

                            save_reply = st.form_submit_button(
                                "💬 Save Reply"
                            )

                            if save_reply:

                                try:

                                    supabase.table(
                                        "support_messages"
                                    ).update({

                                        "admin_reply": reply.strip(),
                                        "status": selected_status,
                                        "replied_at": datetime.now(
                                            timezone.utc
                                        ).isoformat()

                                    }).eq(
                                        "id",
                                        msg["id"]
                                    ).execute()

                                    st.success(
                                        "Reply successfully save ho gaya!"
                                    )

                                    st.rerun()

                                except Exception as e:
                                    st.error(
                                        f"Reply save error: {e}"
                                    )

            else:
                st.info("Abhi koi customer message nahi aaya.")

        except Exception as e:
            st.error(f"Admin Inbox error: {e}")

# -------------------------------
# APPORA FOOTER
# -------------------------------

st.markdown("""
<div class="footer">
    APPORA AI © 2026<br>
    Build Your Ideas. Create Your Apps.
</div>
""", unsafe_allow_html=True)
