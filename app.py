
import streamlit as st
import google.genai as genai
import os
import re
import streamlit.components.v1 as components

st.set_page_config(
    page_title="APPORA AI - AI App Maker",
    page_icon="🚀",
    layout="centered"
)

# APPORA AI DESIGN
st.markdown("""
<style>
.stApp {
    background: linear-gradient(135deg, #071329, #101b3c);
    color: white;
}
header {visibility: hidden;}

.main .block-container {
    max-width: 900px;
    padding-top: 2rem;
}

.brand {
    text-align: center;
    padding: 25px 10px;
}
.brand h1 {
    font-size: 48px;
    font-weight: 900;
    color: white;
    margin-bottom: 0;
}
.brand h1 span {
    background: linear-gradient(90deg,#00d4ff,#a855f7);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
}
.tagline {
    color: #b8c8e8;
    font-size: 17px;
    margin-top: 8px;
}
.panel {
    background: #142344;
    border: 1px solid #29436e;
    border-radius: 18px;
    padding: 22px;
    margin: 15px 0;
}
.stTextInput label, .stTextArea label {
    color: white !important;
}
.stTextInput input, .stTextArea textarea {
    background: #0b1730 !important;
    color: white !important;
    border: 1px solid #38527c !important;
    border-radius: 10px !important;
}
.stButton button, .stDownloadButton button {
    background: linear-gradient(90deg,#087cff,#9333ea);
    color: white;
    border: none;
    border-radius: 12px;
    font-weight: bold;
    padding: 10px 20px;
    width: 100%;
}
.footer {
    text-align: center;
    color: #8da4c8;
    padding: 25px 5px;
    font-size: 13px;
}
</style>
""", unsafe_allow_html=True)

# BRAND HEADER
st.markdown("""
<div class="brand">
    <h1>🚀 APPORA <span>AI</span></h1>
    <div class="tagline">AI App Maker</div>
    <p style="color:white;font-size:18px;margin-top:20px;">
        Build Your Ideas. Create Your Apps.
    </p>
</div>
""", unsafe_allow_html=True)

st.markdown("""
<div class="panel">
    <h3 style="color:#48cfff;">✨ Apna Idea, Apna App!</h3>
    <p style="color:#c5d4ef;">
    Apni zaroorat likhiye aur AI se apna mobile-friendly web app banwaiye.
    Coding ki zaroorat nahi!
    </p>
</div>
""", unsafe_allow_html=True)

# API KEY
api_key = os.getenv("GEMINI_API_KEY")

try:
    if not api_key:
        api_key = st.secrets["GEMINI_API_KEY"]
except Exception:
    pass

# USER INPUT
st.markdown("### 🛠️ Create Your App")

app_name = st.text_input(
    "Apne App ka naam likhein",
    placeholder="Example: My Shop Manager"
)

idea = st.text_area(
    "Kaisa app banana hai? Apni zaroorat likhein",
    placeholder="Example: Mujhe ek shop management app chahiye jisme income, expense aur profit calculate ho...",
    height=150
)

# GENERATE APP
if st.button("🚀 Generate My App"):

    if not api_key:
        st.error("Gemini API key abhi connect nahi hui hai.")

    elif not app_name.strip() or not idea.strip():
        st.warning("App ka naam aur uski zaroorat dono likhein.")

    else:
        try:
            with st.spinner("APPORA AI aapka app bana raha hai..."):

                client = genai.Client(api_key=api_key)

                prompt = f"""
You are APPORA AI, an expert web app developer.

Create a complete, working, mobile-friendly web application.

App name: {app_name}

User requirements:
{idea}

Requirements:
1. Create a beautiful and professional design.
2. Make it responsive for mobile and desktop.
3. Include working buttons and functions.
4. Use HTML, CSS and JavaScript inside one HTML file.
5. Do not require external libraries unless absolutely necessary.
6. Return only complete HTML code.
7. Start with <!DOCTYPE html> and end with </html>.
8. Do not use Markdown code fences.
"""

                response = client.models.generate_content(
                    model="gemini-flash-latest",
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
                        file_name="appora_generated_app.html",
                        mime="text/html"
                    )

                else:
                    st.error(
                        "HTML code nahi mila. Dobara try karein."
                    )

        except Exception as e:
            st.error(f"Error: {e}")

st.markdown("""
<div class="footer">
    APPORA AI © 2026<br>
    Build Your Ideas. Create Your Apps.
</div>
""", unsafe_allow_html=True)
