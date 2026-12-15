
import streamlit as st
import google.genai as genai
import streamlit.components.v1 as components
from supabase import create_client
import re
import json
import uuid
import requests
from datetime import datetime, timezone
from collections import Counter

ADMIN_EMAIL = "mahenderdeshwalia@gmail.com"

st.set_page_config(
    page_title="APPORA AI | AI App Builder for Small Businesses in India",
    page_icon="🚀",
    layout="centered"
)

# Public, crawlable introduction: Streamlit uses header/text content when
# preparing search-result descriptions for public Community Cloud apps.
st.header("APPORA AI – Create Your Own Business App with AI")
st.text(
    "APPORA AI helps small businesses and creators build apps with AI, "
    "manage app data online, and create branded Android APKs without "
    "needing to write code. Explore the app maker and start building."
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
