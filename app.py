
import streamlit as st
import google.genai as genai
import os
import re
import streamlit.components.v1 as components

st.set_page_config(page_title="My AI App Maker", page_icon="🤖")

st.title("🤖 My AI App Maker")
st.write("Apni zaroorat bataiye aur AI se apna app banwaiye!")

api_key = os.getenv("GEMINI_API_KEY")

try:
    if not api_key:
        api_key = st.secrets["GEMINI_API_KEY"]
except Exception:
    pass

app_name = st.text_input("Apne App ka naam likhein")
idea = st.text_area("Kaisa app banana hai? Apni zaroorat likhein")

if st.button("Generate My App"):
    if not api_key:
        st.error("Gemini API key abhi connect nahi hui hai.")
    elif not app_name.strip() or not idea.strip():
        st.warning("App ka naam aur uski zaroorat dono likhein.")
    else:
        try:
            with st.spinner("AI aapka app bana raha hai..."):
                client = genai.Client(api_key=api_key)

                prompt = f"""
Create a complete, working, mobile-friendly web app.
App name: {app_name}
User requirements: {idea}

Return only complete HTML code.
Include CSS and JavaScript inside the HTML.
Start with <!DOCTYPE html> and end with </html>.
Do not use Markdown code fences.
"""
                response = client.models.generate_content(
                     model="gemini-3.5-flash-lite",
                    contents=prompt
                )

                result = response.text
                match = re.search(
                    r"<!DOCTYPE html>.*?</html>",
                    result,
                    re.IGNORECASE | re.DOTALL
                )

                if match:
                    html = match.group(0)
                    st.success("Aapka App Taiyar Hai!")
                    components.html(html, height=600, scrolling=True)
                    st.download_button(
                        "Download My App",
                        data=html,
                        file_name="my_app.html",
                        mime="text/html"
                    )
                else:
                    st.error("HTML code nahi mila. Dobara try karein.")

        except Exception as e:
            st.error(f"Error: {e}")
