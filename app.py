
import streamlit as st
import google.genai as genai
import streamlit.components.v1 as components
from supabase import create_client
import re
from datetime import datetime, timezone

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

        new_email = st.text_input(
            "Your Email Address",
            key="signup_email",
            placeholder="Enter your Gmail"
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

            if not new_email.strip() or not new_password:
                st.warning("Email aur password bharein.")

            elif len(new_password) < 6:
                st.warning("Password kam se kam 6 characters ka hona chahiye.")

            elif new_password != confirm_password:
                st.warning("Dono passwords match nahi kar rahe.")

            else:
                try:
                    response = supabase.auth.sign_up({
                        "email": new_email.strip(),
                        "password": new_password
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

    except Exception as e:
        st.error(f"User verification error: {e}")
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

Create a complete working mobile-friendly web application.

App name: {app_name}

User requirements:
{idea}

Requirements:
1. Create a professional and beautiful design.
2. Make it responsive for mobile and desktop.
3. Include working buttons and functions.
4. Use HTML, CSS and JavaScript inside one HTML file.
5. Do not require external libraries unless necessary.
6. Return only complete HTML code.
7. Start with <!DOCTYPE html> and end with </html>.
"""

                    response = client.models.generate_content(
                        model="gemini-3.8-flash",
                        contents=prompt
                    )

                    result = response.text or ""

                    match = re.search(
                        r"<!DOCTYPE html>.*?</html>",
                        result,
                        re.IGNORECASE | re.DOTALL
                    )

                    if match:

                        html = match.group(0)

                        st.success("🎉 Aapka App Taiyar Hai!")

                        st.markdown("### 👀 App Preview")

                        components.html(
                            html,
                            height=600,
                            scrolling=True
                        )

                        st.download_button(
                            "📥 Download My App",
                            data=html,
                            file_name=(
                                app_name.strip().replace(" ", "_") + ".html"
                            ),
                            mime="text/html"
                        )

                        if app_name not in st.session_state.my_apps:
                            st.session_state.my_apps.append(app_name)

                    else:
                        st.error("HTML code nahi mila. Dobara try karein.")

            except Exception as e:
                st.error(f"Error: {e}")

    # MY APPS
    st.divider()

    st.markdown("### 📱 My Apps")

    if st.session_state.my_apps:

        for app in st.session_state.my_apps:
            st.write("✅", app)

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
