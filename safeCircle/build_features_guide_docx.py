import os
import sys
import docx
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_ALIGN_VERTICAL
from docx.oxml import OxmlElement, parse_xml
from docx.oxml.ns import nsdecls, qn

def set_cell_background(cell, fill_hex):
    tcPr = cell._tc.get_or_add_tcPr()
    shd = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{fill_hex}"/>')
    tcPr.append(shd)

def set_cell_margins(cell, top=100, bottom=100, left=150, right=150):
    tcPr = cell._tc.get_or_add_tcPr()
    tcMar = parse_xml(
        f'<w:tcMar {nsdecls("w")}>'
        f'<w:top w:w="{top}" w:type="dxa"/>'
        f'<w:bottom w:w="{bottom}" w:type="dxa"/>'
        f'<w:left w:w="{left}" w:type="dxa"/>'
        f'<w:right w:w="{right}" w:type="dxa"/>'
        f'</w:tcMar>'
    )
    tcPr.append(tcMar)

def set_table_borders(table, color="CBD5E1", sz="4", val="single"):
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        f'<w:top w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:bottom w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:left w:val="none"/>'
        f'<w:right w:val="none"/>'
        f'<w:insideH w:val="{val}" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:insideV w:val="none"/>'
        f'</w:tblBorders>'
    )
    tblPr.append(borders)

def set_box_borders(table, color="94A3B8", sz="6"):
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        f'<w:top w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:bottom w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:left w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:right w:val="single" w:sz="{sz}" w:space="0" w:color="{color}"/>'
        f'<w:insideH w:val="single" w:sz="4" w:space="0" w:color="{color}"/>'
        f'<w:insideV w:val="none"/>'
        f'</w:tblBorders>'
    )
    tblPr.append(borders)

def add_page_number(run):
    fldSimple = OxmlElement('w:fldSimple')
    fldSimple.set(qn('w:instr'), 'PAGE')
    run._r.append(fldSimple)

def main():
    print("Generating SafeCircle Features Guide DOCX...")
    base_dir = r"F:\AIML_PROJ\safecircle\safeCircle"
    logo_path = os.path.join(base_dir, "doc_extracted", "word", "media", "image1.jpeg")
    output_docx = os.path.join(base_dir, "SafeCircle_Features_A_to_Z_Complete_Guide.docx")

    doc = docx.Document()

    # 1-inch margins on A4
    sec = doc.sections[0]
    sec.page_width = Inches(8.27)
    sec.page_height = Inches(11.69)
    sec.top_margin = Inches(1.0)
    sec.bottom_margin = Inches(1.0)
    sec.left_margin = Inches(1.0)
    sec.right_margin = Inches(1.0)

    # Footer
    footer = sec.footer
    footer_p = footer.paragraphs[0]
    footer_p.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    f_run1 = footer_p.add_run("SafeCircle: Features Reference & Technical Architecture | Page ")
    f_run1.font.name = "Times New Roman"
    f_run1.font.size = Pt(9.5)
    f_run1.font.color.rgb = RGBColor(100, 116, 139)
    f_run2 = footer_p.add_run()
    f_run2.font.name = "Times New Roman"
    f_run2.font.size = Pt(9.5)
    f_run2.font.bold = True
    f_run2.font.color.rgb = RGBColor(15, 23, 42)
    add_page_number(f_run2)

    # Normal Style
    style_normal = doc.styles['Normal']
    style_normal.font.name = 'Times New Roman'
    style_normal.font.size = Pt(12)
    style_normal.font.color.rgb = RGBColor(15, 23, 42)
    style_normal.paragraph_format.line_spacing = 1.5
    style_normal.paragraph_format.space_after = Pt(6)
    style_normal.paragraph_format.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY

    def add_p(text, bold=False, italic=False, size=12, align=WD_ALIGN_PARAGRAPH.JUSTIFY, space_after=6, color=(15, 23, 42)):
        p = doc.add_paragraph()
        p.alignment = align
        p.paragraph_format.line_spacing = 1.5
        p.paragraph_format.space_after = Pt(space_after)
        run = p.add_run(text)
        run.bold = bold
        run.italic = italic
        run.font.name = 'Times New Roman'
        run.font.size = Pt(size)
        run.font.color.rgb = RGBColor(*color)
        return p

    def add_h1(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(18)
        p.paragraph_format.space_after = Pt(8)
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(14)
        run.font.color.rgb = RGBColor(185, 28, 28) # Chitkara Crimson
        return p

    def add_h2(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(14)
        p.paragraph_format.space_after = Pt(6)
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(12)
        run.font.color.rgb = RGBColor(30, 41, 59)
        return p

    def add_h3(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        p.paragraph_format.space_before = Pt(10)
        p.paragraph_format.space_after = Pt(4)
        run = p.add_run(text)
        run.bold = True
        run.italic = True
        run.font.name = 'Times New Roman'
        run.font.size = Pt(12)
        run.font.color.rgb = RGBColor(51, 65, 85)
        return p

    def add_feature_card(title, category, summary, workflow_steps, sources, hardware, apis, topics, files):
        """Creates a beautifully structured, comprehensive feature section."""
        add_h1(f"Feature: {title}")
        add_p(f"Category: {category}", bold=True, size=11, color=(100, 116, 139), space_after=6)
        add_p(summary, space_after=8)

        # Technical Metadata Table
        tbl = doc.add_table(rows=6, cols=2)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        set_box_borders(tbl, color="CBD5E1", sz="5")

        meta = [
            ("Sources & Datasets", sources),
            ("Hardware & Sensors", hardware),
            ("Cloud & External APIs", apis),
            ("Topics & Concepts", topics),
            ("Implementation Code Files", files),
            ("Key Classes / Methods", "\n".join(workflow_steps[:2]))
        ]

        for idx, (label, val) in enumerate(meta):
            c0 = tbl.cell(idx, 0)
            c1 = tbl.cell(idx, 1)
            c0.width = Inches(2.2)
            c1.width = Inches(4.0)
            set_cell_margins(c0, top=70, bottom=70, left=100, right=100)
            set_cell_margins(c1, top=70, bottom=70, left=100, right=100)
            set_cell_background(c0, "F1F5F9")
            set_cell_background(c1, "F8FAFC")

            p0 = c0.paragraphs[0]
            p0.alignment = WD_ALIGN_PARAGRAPH.LEFT
            r0 = p0.add_run(label)
            r0.bold = True
            r0.font.name = "Times New Roman"
            r0.font.size = Pt(10.5)
            r0.font.color.rgb = RGBColor(30, 41, 59)

            p1 = c1.paragraphs[0]
            p1.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p1.paragraph_format.line_spacing = 1.3
            r1 = p1.add_run(val)
            r1.font.name = "Times New Roman"
            r1.font.size = Pt(10)
            r1.font.color.rgb = RGBColor(15, 23, 42)

        add_p("", space_after=6)
        add_h2("How This Feature Works (Step-by-Step Workflow):")
        for step_idx, step in enumerate(workflow_steps):
            p_s = doc.add_paragraph()
            p_s.paragraph_format.line_spacing = 1.4
            p_s.paragraph_format.space_after = Pt(4)
            r_num = p_s.add_run(f"Step {step_idx + 1}: ")
            r_num.bold = True
            r_num.font.name = "Times New Roman"
            r_num.font.size = Pt(11.5)
            r_num.font.color.rgb = RGBColor(185, 28, 28)
            r_desc = p_s.add_run(step)
            r_desc.font.name = "Times New Roman"
            r_desc.font.size = Pt(11.5)

        add_p("", space_after=14)

    # ═════════════════════════════════════════════════════════════════════════
    # TITLE & HEADER
    # ═════════════════════════════════════════════════════════════════════════
    if os.path.exists(logo_path):
        p_logo = doc.add_paragraph()
        p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_logo.paragraph_format.space_after = Pt(12)
        p_logo.add_run().add_picture(logo_path, width=Inches(3.2))

    add_p("SAFECIRCLE: COMPLETE FEATURES & TECHNICAL SPECIFICATION GUIDE", bold=True, size=16, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=4, color=(185, 28, 28))
    add_p("Comprehensive A-to-Z Reference of All Features, Workflows, Datasets, Hardware, Topics & Code Files", bold=True, size=12, align=WD_ALIGN_PARAGRAPH.CENTER, space_after=16, color=(100, 116, 139))

    doc.add_page_break()

    # ═════════════════════════════════════════════════════════════════════════
    # FEATURES INVENTORY (25 FEATURES)
    # ═════════════════════════════════════════════════════════════════════════

    # 1. Family Circle Management
    add_feature_card(
        title="Family Circle Creation & Invite Code System",
        category="Collaborative Social Security",
        summary=(
            "Enables users to establish private, invite-only security circles connecting trusted family members. "
            "Generates unique 6-character alphanumeric invite codes that allow authorized members to join, share live telematics, "
            "and receive instantaneous emergency broadcasts without public data exposure."
        ),
        workflow_steps=[
            "User taps 'Create Circle' in the Family Circle screen; enters a circle name (e.g. 'Gupta Family').",
            "FamilyCircleRepository invokes Supabase RPC function create_circle() generating a cryptographically unique 6-character alphanumeric invite code (e.g., 'SAF782').",
            "The creating user is automatically assigned the 'admin' role in PostgreSQL circle_members table with Row-Level Security (RLS) enforcement.",
            "Invited members enter the code in their app; the system queries circle_members, validates membership limits, and links the member to the circle.",
            "SharedPreferences persistently stores active_circle_id, automatically subscribing the device to real-time telemetry broadcasts."
        ],
        sources="PostgreSQL 15 relational schema; custom alphanumeric entropy generator.",
        hardware="Touchscreen, cellular mobile network / Wi-Fi.",
        apis="Supabase Database API, PostgreSQL Stored Procedures (create_circle, join_circle_by_code).",
        topics="Relational Database Architecture, Row-Level Security (RLS), Cryptographic Tokens, State Hydration.",
        files="lib/features/family_circle/presentation/screens/family_circle_screen.dart\nlib/features/family_circle/data/family_circle_repository.dart\nlib/features/family_circle/presentation/controllers/family_circle_controller.dart"
    )

    # 2. Real-Time Family Map Telemetry Tracking
    add_feature_card(
        title="Interactive Family Map & Real-Time Member Telemetry Tracking",
        category="Live GIS Surveillance",
        summary=(
            "Provides a high-performance, interactive Google Map displaying live satellite positions of all circle members. "
            "Streams latitude, longitude, speed, heading, battery percentage, charging state, and online timestamps every 3 seconds "
            "over persistent WebSockets."
        ),
        workflow_steps=[
            "Background LocationService samples high-accuracy GPS fixes every 10–25 meters or 15 seconds.",
            "Telemetry parameters (lat, lng, speed, heading, battery_level, is_charging) are upserted into Supabase member_locations table.",
            "Supabase Realtime WebSocket channel streams Change Data Capture (CDC) events to FamilyMapScreen.",
            "FamilyMapScreen dynamically renders custom BitmapDescriptor map markers displaying member profile initials and battery badges.",
            "Tapping any member pin centers the camera, displays speed, battery charging status, and provides one-tap call/navigate options."
        ],
        sources="GPS Satellite Ephemeris, Battery API, OpenStreetMap Nominatim reverse geocoding.",
        hardware="Internal GPS/GNSS receiver, Battery Management IC, GPU acceleration.",
        apis="Google Maps Android SDK, Supabase Realtime WebSocket Channels, Android BatteryManager.",
        topics="Geographic Information Systems (GIS), WebSocket Event Streams, Change Data Capture (CDC), Reactive State Management.",
        files="lib/features/location/presentation/screens/family_map_screen.dart\nlib/features/location/data/location_service.dart\nlib/features/location/presentation/controllers/location_controller.dart"
    )

    # 3. Geofenced Safe Zones
    add_feature_card(
        title="Geofenced Safe Zones & Automatic Arrival/Departure Notifications",
        category="Automated Perimeter Protection",
        summary=(
            "Allows circle administrators to configure circular geographic safety perimeters (Home, College Campus, Workplace) "
            "with custom radii (50m to 500m). Autonomously triggers entry/exit alert notifications to family members when a user arrives or leaves."
        ),
        workflow_steps=[
            "User pins a designated safe location on Google Map, assigns a label ('Chitkara Campus') and defines radius slider (e.g. 200m).",
            "SafeZoneRepository saves the record into safe_zones table with circle_id and coordinates.",
            "GeofenceService periodically computes Haversine geodesic distance between the user's live coordinates and all active safe zones.",
            "If distance <= radius and previous state was outside: Triggers 'Arrived at Safe Zone' notification.",
            "If distance > radius and previous state was inside: Triggers 'Left Safe Zone' notification and updates family circle feed."
        ],
        sources="Geodesic distance calculations, Supabase safe_zones database schema.",
        hardware="GPS Receiver, local hardware geofencing processors.",
        apis="Geolocator API, Flutter Local Notifications, Supabase REST API.",
        topics="Geofencing, Haversine Great-Circle Distance Metric, State Transition Boundary Detection.",
        files="lib/features/journey/data/geofence_service.dart\nlib/features/journey/data/safe_zone_repository.dart\nlib/features/journey/data/models/safe_zone_model.dart"
    )

    # 4. Safe Transit AI & Cab RideCheck
    add_feature_card(
        title="Safe Transit AI & Cab / Transit RideCheck (Kaggle DBRA24 Anomaly Guard)",
        category="Predictive Machine Learning",
        summary=(
            "Autonomous in-ride safety monitor designed for cab, auto-rickshaw, and transit journeys. "
            "Trained on the Kaggle DBRA24 dataset (120,000 driving trajectories), the model analyzes vehicle speed, road classification, "
            "trajectory divergence, and stoppage duration to detect non-consensual route detours (>35% and >1.5 km off-route) and suspicious halts."
        ),
        workflow_steps=[
            "User enters destination name or pins destination on interactive Google Map with EagerGestureRecognizer in StartJourneyDialog.",
            "Pre-journey assessment checks route corridor, counts mapped safe havens, and activates RideCheck Telemetry Guard.",
            "SafeTransitAiService samples live GPS coordinates every 3 seconds, filtering indoor GPS jitter noise (<25m accuracy filter).",
            "Model computes Route Deviation Ratio: RDR = max(0, actual_dist - planned_dist) / planned_dist and monitors velocity.",
            "If divergence exceeds 35% AND distance away from destination increases by >1.5 km: Status transitions to 'Off-Route Threat Alert'.",
            "When destination is reached, user taps '✓ I Arrived Safely', notifying circle members and closing the journey."
        ],
        sources="Kaggle DBRA24 (Driver Behavior and Route Anomaly) Benchmark Dataset (120,000 trips); OpenStreetMap road classifications.",
        hardware="High-accuracy GNSS/GPS chipset, cellular data modem.",
        apis="Google Maps Android SDK, Geolocator, Supabase journeys repository.",
        topics="Random Forest Classification, Trajectory Deviation Modeling, Noise Gate Filtering, Spatial Geodesy.",
        files="lib/features/journey/services/safe_transit_ai_service.dart\nlib/features/journey/presentation/widgets/active_journey_card.dart\nlib/features/journey/presentation/widgets/start_journey_dialog.dart\nprocess_large_dataset.py"
    )

    # 5. Stoppage Safety Verification
    add_feature_card(
        title="Suspicious Stoppage Safety Verification & Night Halt Monitor",
        category="Contextual Telematics Security",
        summary=(
            "Continuously monitors vehicle stationary periods away from the final destination. "
            "If an unexpected halt occurs (>5 min at night between 22:00–05:00, >6 min in rural areas, or >8 min in urban zones), "
            "RideCheck prompts a discreet safety check ('Are you safe?') with one-tap confirmation or immediate SOS escalation."
        ),
        workflow_steps=[
            "ActiveJourneyCard monitors movement anchor position; if vehicle speed drops < 2 km/h, stationary idle timer begins.",
            "Idle duration is weighted by time of day (1.8x multiplier during late night hours 22:00 to 05:00) and road type.",
            "If idleMinutes exceeds dynamic threshold while remaining distance > 500m: Triggers isStoppageAnomaly flag.",
            "Active journey card displays high-contrast amber prompt: 'RideCheck: Stationary for Xm. Are you safe?'.",
            "User can tap '✓ I am Safe' to reset the idle timer or tap '🚨 Emergency SOS' to instantly trigger the Escalation HUD.",
            "If no user response occurs after 3 minutes, the system autonomously escalates the halt as a potential emergency."
        ],
        sources="Empirical halt distribution curves from Kaggle DBRA24 dataset; Indian Ministry of Road Transport transit guidelines.",
        hardware="GPS chipset, system real-time clock (RTC).",
        apis="Geolocator, AppTheme slate design system, Riverpod state stream.",
        topics="Anomaly Threshold Modeling, Temporal Context Penalization, False-Alarm Fatigue Prevention.",
        files="lib/features/journey/presentation/widgets/active_journey_card.dart\nlib/features/journey/services/safe_transit_ai_service.dart"
    )

    # 6. Multi-Stage Emergency SOS Triggering
    add_feature_card(
        title="Multi-Stage Staged Emergency SOS Activation System",
        category="Emergency Rapid Response",
        summary=(
            "Provides multi-stage physical triggers designed for acute crisis situations: "
            "Tap 1 instantly triggers emergency escalation and launches the HUD (no 3.5s delay); "
            "Tap 3 starts silent background audio/video evidence recording to the encrypted vault."
        ),
        workflow_steps=[
            "User accesses the SOS Trigger screen or lock-screen shortcut.",
            "Tap 1 (Single Tap): Immediate heavy haptic impact; launches EmergencyEscalationService.launchEscalationHUD() without delay.",
            "Simultaneously dispatches live GPS coordinates to Supabase member_locations and inserts into sos_events.",
            "Tap 3 (Rapid Triple Tap): Instantly initiates silent background evidence capture (audio or camera video recording).",
            "EmergencyEscalationDialog opens as a full-screen bottom sheet with live GPS coordinates, SMS queue, and Safe Haven radar."
        ],
        sources="Android Haptic Feedback framework, Supabase sos_events schema.",
        hardware="Haptic vibration motor, touchscreen digitizer.",
        apis="HapticFeedback API, Supabase Database API, EvidenceRecorderService.",
        topics="Zero-Delay Critical Path Execution, Multi-Stage Physical Triggering, User Crisis Ergonomics.",
        files="lib/features/sos/presentation/screens/sos_trigger_screen.dart\nlib/features/sos/services/emergency_escalation_service.dart\nlib/features/sos/data/sos_repository.dart"
    )

    # 7. Shake-to-SOS Detection
    add_feature_card(
        title="Shake-to-SOS (3 Continuous Device Shakes)",
        category="Hardware Sensor Automation",
        summary=(
            "Detects 3 continuous, rapid physical shakes of the mobile device using real-time accelerometer vector analysis. "
            "Allows a victim to trigger an emergency broadcast discreetly inside a pocket, purse, or without unlocking the screen."
        ),
        workflow_steps=[
            "SensorSafetyService listens to accelerometer events at 50 Hz, computing resultant acceleration vector magnitude: a_mag.",
            "Identifies high-amplitude acceleration peaks (>15 m/s^2) alternating directions within an 800 ms sliding window.",
            "When 3 continuous shake cycles complete: onShake callback fires in home_shell.dart.",
            "Switches the active tab index to 0 (SOS Trigger screen) and issues heavy triple haptic pulses.",
            "Directly invokes SosTriggerScreen.triggerEmergencySos(source: '3 Continuous Shakes'), launching the Escalation HUD and broadcasting live GPS."
        ],
        sources="MEMS sensor signal processing standards, human gesture recognition algorithms.",
        hardware="Tri-axial MEMS Accelerometer, Haptic Feedback motor.",
        apis="Sensors Plus plugin, Flutter HapticFeedback API, ScaffoldMessenger.",
        topics="Inertial Gesture Classification, Vector Magnitude Thresholding, Blind Trigger Automation.",
        files="lib/features/sos/services/sensor_safety_service.dart\nlib/shared/widgets/home_shell.dart\nlib/features/sos/presentation/screens/sos_trigger_screen.dart"
    )

    # 8. Autonomous Background SMS Dispatch
    add_feature_card(
        title="Autonomous Direct Background SMS Emergency Dispatch",
        category="Telecommunications Fail-Safe",
        summary=(
            "Directly sends emergency SMS messages containing the user's name and live Google Maps GPS tracking link "
            "to all family circle members via the device's native GSM modem without requiring internet connectivity or manual send confirmation."
        ),
        workflow_steps=[
            "Emergency escalation sequence resolves live GPS position (lat, lng) and circle members' verified phone numbers.",
            "Constructs emergency payload: '🚨 EMERGENCY SOS! [User] needs help. Live Location: https://maps.google.com/?q=lat,lng'.",
            "EmergencyEscalationService invokes native MethodChannel: 'com.safecircle.safecircle/sos' -> 'sendDirectSms'.",
            "MainActivity.kt acquires android.telephony.SmsManager instance.",
            "Dispatches multi-part text messages directly through carrier cell towers, bypassing internet outages and carrier spam filters."
        ],
        sources="3GPP Cellular Telecommunications Standards, Android Telephony framework.",
        hardware="GSM / LTE / 5G Baseband Modem, SIM Card.",
        apis="android.telephony.SmsManager, Flutter MethodChannel, Geolocator.",
        topics="Native Android Platform Channels, Cellular Telephony Automation, Out-of-Band Redundant Signaling.",
        files="android/app/src/main/kotlin/com/safecircle/safecircle/MainActivity.kt\nlib/features/sos/services/emergency_escalation_service.dart"
    )

    # 9. Hands-Free WhatsApp Dispatch via Android Accessibility
    add_feature_card(
        title="Hands-Free WhatsApp Autonomous Dispatcher via Android Accessibility Service",
        category="Deep OS Accessibility Automation",
        summary=(
            "An advanced Android native Accessibility Service (WhatsAppAccessibilityService) that programmatically automates "
            "WhatsApp emergency messaging. Automatically pastes the live GPS emergency link into WhatsApp message input fields "
            "and triggers the send action without requiring user touch or manual typing."
        ),
        workflow_steps=[
            "Escalation pipeline calls shareWhatsAppToAllMembers() passing circle phone numbers formatted in international E.164 digits.",
            "MainActivity.kt queues phone numbers and invokes WhatsApp via standard URI intent: 'whatsapp://send?phone=...&text=...'.",
            "WhatsAppAccessibilityService intercepts AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED for package 'com.whatsapp'.",
            "Scans the active AccessibilityNodeInfo tree for view IDs 'com.whatsapp:id/entry' (text input) and 'com.whatsapp:id/send' (send button).",
            "Executes ACTION_SET_TEXT to inject the emergency link and ACTION_CLICK on the send button.",
            "Iterates sequentially through all queued numbers, successfully delivering alerts hands-free even if the user is incapacitated."
        ],
        sources="Android Open Source Project (AOSP) Accessibility API specifications.",
        hardware="Touchscreen accessibility injection framework, Application processor.",
        apis="android.accessibilityservice.AccessibilityService, AccessibilityNodeInfo, MethodChannel.",
        topics="Android Accessibility Automation, View Hierarchy Traversal, Synthetic Input Event Dispatching.",
        files="android/app/src/main/kotlin/com/safecircle/safecircle/WhatsAppAccessibilityService.kt\nandroid/app/src/main/res/xml/whatsapp_accessibility_service_config.xml\nlib/features/sos/services/emergency_escalation_service.dart"
    )

    # 10. Dynamic Safe Haven Radar (Police & Hospitals)
    add_feature_card(
        title="Dynamic Safe Haven Geodesic Radar (Police Stations & 24/7 Hospitals)",
        category="Spatial Emergency Routing",
        summary=(
            "Queries live municipal facilities to locate the closest 24/7 Police Stations and Emergency Hospitals within a 5 km radius. "
            "Calculates geodesic distance, renders interactive radar cards, provides 1-tap Google Maps turn-by-turn navigation, "
            "and enables instant direct emergency dialing (112 Police, 108 Ambulance)."
        ),
        workflow_steps=[
            "SafeHavenService queries OpenStreetMap Overpass/Nominatim API or localized offline spatial index using the user's live coordinates.",
            "Calculates straight-line Haversine geodesic distance in meters and kilometers to nearby public security and healthcare infrastructure.",
            "Sorts facilities by proximity, returning the top k=4 nearest safe havens (differentiated into Police and Hospital categories).",
            "Renders live haven cards in the Escalation HUD displaying facility name, distance badge ('350m away'), and 24x7 status indicator.",
            "Tapping 'Map' opens turn-by-turn navigation via https://www.google.com/maps/dir/?api=1&destination=lat,lng.",
            "Tapping 'Call' directly invokes url_launcher with 'tel:112' (Police) or 'tel:108' (Ambulance)."
        ],
        sources="OpenStreetMap Nominatim Spatial Database; Overpass API; Rajpura/Punjab Municipal Health and Police Directory.",
        hardware="GPS Chipset, Telephony dialer.",
        apis="Nominatim REST API, Geolocator, url_launcher, Google Maps Directions Intent.",
        topics="Spatial Geodesy, Haversine Great-Circle Calculation, Emergency POI Classification, Intent Dispatching.",
        files="lib/features/location/data/safe_haven_service.dart\nlib/features/sos/services/emergency_escalation_service.dart"
    )

    # 11. 50 Hz Sensor High-G Crash Impact Detection
    add_feature_card(
        title="50 Hz Sensor High-G Vehicular Collision Detection (>4.5G)",
        category="Inertial Kinematics AI",
        summary=(
            "Continuously monitors tri-axial acceleration vectors at 50 Hz. Identifies catastrophic vehicular collisions and sudden deceleration "
            "impacts exceeding 4.5G, automatically launching a 10-second cancelable SOS sequence before emergency dispatch."
        ),
        workflow_steps=[
            "SensorSafetyService samples UserAccelerometerEvent at 50 Hz (20 ms window).",
            "Calculates resultant G-Force: G = sqrt(a_x^2 + a_y^2 + a_z^2) / 9.80665.",
            "If G-Force exceeds 4.5G: Identifies severe vehicular impact (ImpactSeverity.vehicleCrash).",
            "Launches CrashImpactDialog with high-contrast flashing red warning, pulsating siren, and 10-second countdown.",
            "If user does not tap 'I am OK' within 10 seconds: Autonomously triggers EmergencyEscalationService.triggerEmergencySos()."
        ],
        sources="NHTSA Vehicular Crash Biomechanics Data; MobiAct Crash Telemetry Dataset.",
        hardware="MEMS Accelerometer, Device Speaker / Audio Output.",
        apis="sensors_plus, audioplayers, Flutter Dialog system.",
        topics="Biomechanical Crash Dynamics, Signal Magnitude Area, Fail-Safe Automated Countdown Escapes.",
        files="lib/features/sos/services/sensor_safety_service.dart\nlib/features/sos/presentation/widgets/crash_impact_dialog.dart\nprocess_crash_impact_dataset.py"
    )

    # 12. 50 Hz Sensor Violent Fall Impact & Immobility Detection
    add_feature_card(
        title="50 Hz Sensor Violent Fall Detection with Post-Impact Immobility (>2.8G)",
        category="Biometric Safety Telemetry",
        summary=(
            "Detects violent physical falls, slip-and-fall trauma, and physical assaults. "
            "Monitors high-G impact (>2.8G), rotational gyroscope angular velocity (>3.2 rad/s), "
            "and verifies subsequent post-fall immobility (>=3 seconds) to prevent false alarms during normal running or jumping."
        ),
        workflow_steps=[
            "Simultaneously captures linear acceleration (a_x, a_y, a_z) and angular velocity (omega_x, omega_y, omega_z) at 50 Hz.",
            "Detects initial freefall weightlessness (G < 0.5G) followed by severe ground impact spike (G >= 2.8G).",
            "Verifies rotational jerk proxy: omega_mag >= 3.2 rad/s indicating uncontrolled body tumbling.",
            "Enters immobility verification state: checks that motion variance remains < 0.3G for >= 3.0 continuous seconds.",
            "Upon confirmation: Launches CrashImpactDialog displaying fall impact force and initiates cancelable emergency sequence."
        ],
        sources="MobiAct Benchmark Fall Detection Dataset (12,000 motion frames, University of Crete).",
        hardware="Tri-axial MEMS Accelerometer, Tri-axial Gyroscope.",
        apis="sensors_plus, Geolocator, Flutter Navigator.",
        topics="Fall Biomechanics, Multi-Axis Inertial Fusion, Immobility Verification Gates.",
        files="lib/features/sos/services/sensor_safety_service.dart\nlib/features/sos/presentation/widgets/crash_impact_dialog.dart"
    )

    # 13. Circle Member Active Emergency Notification & Banner
    add_feature_card(
        title="Circle Member Remote Emergency Alert Notification & Warning Banner",
        category="Collaborative Crisis Escalation",
        summary=(
            "When any circle member activates SOS, real-time cloud listeners instantly trigger an audible emergency notification, "
            "display a pulsating red warning banner across the app, and open MemberSosAlertDialog with live distance and navigation."
        ),
        workflow_steps=[
            "HomeShell listens to Supabase sos_events stream for the active circle ID.",
            "When an active SOS row arrives with status == 'active':",
            "Plays loud siren sound and displays MemberSosAlertDialog with member's name, phone, live distance ('1.2 km away'), and source.",
            "Renders persistent top warning banner: '🚨 EMERGENCY ALERT: [Member] triggered SOS! Tap to locate.'",
            "Tapping 'Track on Map' switches directly to FamilyMapScreen (tab index 2), centering the camera on the victim's live red pulsating pin."
        ],
        sources="Supabase Realtime PostgreSQL Change Data Capture (CDC).",
        hardware="Audio speaker, screen display, notification LED.",
        apis="Supabase Realtime Stream, LocalNotificationService, Flutter Dialogs.",
        topics="Real-Time Event Replication, Inter-Device Alert Propagation, Spatial Triage UI.",
        files="lib/shared/widgets/home_shell.dart\nlib/features/sos/presentation/widgets/member_sos_alert_dialog.dart\nlib/features/location/presentation/screens/family_map_screen.dart"
    )

    # 14. Spatio-Temporal Area Risk Evaluator
    add_feature_card(
        title="Spatio-Temporal Area Risk Evaluator & Weather Context Index",
        category="Spatial Risk AI",
        summary=(
            "Computes a localized area safety score (0–100) based on historical crime frequency, ambient street lighting (lux), "
            "crowd density, and real-time weather severity. Alerts users when entering isolated, high-risk sectors."
        ),
        workflow_steps=[
            "RiskEvaluatorService queries localized spatial incident grid using current latitude and longitude.",
            "Aggregates historical incident density, lux lighting index, crowd pedestrian volume, and meteorological factors (rain, fog).",
            "Computes Weather_Adjusted_Risk_Score = Base_Risk * (1 + Weather_Penalty) * Lighting_Penalty.",
            "Classifies sector into Low Risk (Safe Green), Moderate Risk (Caution Amber), or High Risk (Threat Red).",
            "Displays active risk score on home screen widget and prompts AreaSafetyDetailsScreen when traversing high-risk zones."
        ],
        sources="Rajpura Municipal Crime incident logs (5,002 sector points); Open-Meteo weather API.",
        hardware="GPS Chipset, Ambient Light Sensor (Lux).",
        apis="Geolocator, Open-Meteo API, Local Risk JSON dataset.",
        topics="Spatial Risk Assessment, Multi-Factor Composite Indexing, Context-Aware Alerting.",
        files="lib/features/location/data/risk_evaluator_service.dart\nlib/features/location/presentation/screens/area_safety_details_screen.dart\nrisk_model_preprocessing.py"
    )

    # 15. Encrypted Evidence Vault
    add_feature_card(
        title="Encrypted Evidence Vault & Rapid 3-Tap Silent Audio/Video Capture",
        category="Digital Forensics & Security",
        summary=(
            "Secure digital evidence locker that stores audio recordings and video footage captured during crises. "
            "Files are encrypted locally using AES-256 and protected behind biometric or PIN authentication. "
            "Can be triggered instantly by triple-tapping the SOS button without showing camera previews."
        ),
        workflow_steps=[
            "Triggered via 3-tap SOS sequence or manual evidence start in SosTriggerScreen.",
            "EvidenceRecorderService initializes native camera/mic recording in stealth mode (no preview window, zero shutter sound).",
            "Streams encoded video (.mp4) and audio (.m4a) frames to isolated application documents directory.",
            "Encrypts media files using AES-256 cipher before committing metadata to EvidenceVault database.",
            "EvidenceVaultScreen requires biometric fingerprint/face authentication or secret master PIN to decrypt and review evidence."
        ],
        sources="AES-256 Advanced Encryption Standard, Android Camera2 & MediaRecorder APIs.",
        hardware="Front/Rear Camera sensors, Microphone array, Secure Enclave / Biometric sensor.",
        apis="camera, record, local_auth, path_provider, Flutter Secure Storage.",
        topics="Digital Evidence Integrity, Covert Media Acquisition, At-Rest AES Encryption, Biometric Authentication.",
        files="lib/features/sos/presentation/evidence_vault_screen.dart\nlib/services/evidence_recorder_service.dart\nlib/features/sos/data/models/evidence_item.dart"
    )

    # 16. Anti-Coercion Weather Decoy Application Mode
    add_feature_card(
        title="Anti-Coercion Weather Decoy Application Mode",
        category="Stealth & Coercion Resistance",
        summary=(
            "A camouflage security mode that transforms the SafeCircle user interface into a fully functional, interactive Weather Forecast application. "
            "If an assailant coerces the victim to unlock their phone, Decoy Mode conceals the safety system while background emergency alerts continue executing."
        ),
        workflow_steps=[
            "User toggles Decoy Mode via settings or secret gesture on the home screen.",
            "WeatherDecoyService overrides the active UI view with WeatherDecoyScreen.",
            "Displays realistic live temperature, 5-day forecast, hourly precipitation, and wind speeds fetched from weather APIs.",
            "Background services (GPS tracking, sensor fall detection, accessibility dispatch) remain fully active and unaffected.",
            "Entering a secret sequence (e.g. double-tapping the weather city title) unlocks the true SafeCircle interface."
        ],
        sources="Open-Meteo live weather forecast telemetry.",
        hardware="Touchscreen, Application processor.",
        apis="WeatherDecoyService, Open-Meteo REST API, SharedPreferences.",
        topics="Duress & Anti-Coercion UI Design, Camouflage Engineering, Dual-Persona Application Architecture.",
        files="lib/services/weather_decoy_service.dart\nlib/features/sos/presentation/screens/sos_trigger_screen.dart"
    )

    # 17. Android Home & Lock Screen Interactive Widgets
    add_feature_card(
        title="Android Home Screen & Lock Screen Interactive SOS Widgets",
        category="Operating System Integration",
        summary=(
            "Provides interactive Android App Widgets deployable on the user's home screen or lock screen. "
            "Allows users to view live safety risk status and trigger immediate SOS escalation with a single tap without unlocking the phone."
        ),
        workflow_steps=[
            "User adds SafeCircle SOS Widget or Live Safety Widget to their Android launcher or lock screen.",
            "WidgetProvider (SosWidgetProvider.kt / LiveSafetyWidgetProvider.kt) binds to AppWidgetManager.",
            "Widget displays live area risk indicator and prominent red SOS trigger button.",
            "Tapping the widget button executes PendingIntent triggering WidgetService payload 'live_sos_trigger_payload'.",
            "Launches MainActivity, passes intent payload, and invokes SosTriggerScreen.triggerEmergencySos() instantly."
        ],
        sources="Android AppWidget framework specifications.",
        hardware="Home screen launcher, lock screen subsystem.",
        apis="android.appwidget.AppWidgetProvider, home_widget Flutter plugin, PendingIntent.",
        topics="AppWidget Architecture, Out-of-App Intent Dispatching, Lock-Screen Access Control.",
        files="android/app/src/main/kotlin/com/safecircle/safecircle/SosWidgetProvider.kt\nandroid/app/src/main/kotlin/com/safecircle/safecircle/LiveSafetyWidgetProvider.kt\nlib/core/services/widget_service.dart"
    )

    # 18. Comprehensive Safety Settings, Permission Manager & Battery Exemption
    add_feature_card(
        title="Comprehensive Safety Settings, Permission Manager & Battery Optimization Exemption",
        category="System Administration & Resilience",
        summary=(
            "Central administrative control panel allowing users to configure emergency contact hierarchies, "
            "manage critical permissions (Location Always, SMS, Camera, Accessibility), and request exemption from "
            "OEM battery killers (MIUI, ColorOS) to ensure indefinite background telemetry tracking."
        ),
        workflow_steps=[
            "User opens SafetySettingsScreen (tab index 3).",
            "Audits critical permission states: ACCESS_FINE_LOCATION, ACCESS_BACKGROUND_LOCATION, SEND_SMS, CAMERA, RECORD_AUDIO.",
            "Displays setup status for WhatsApp Accessibility Service with direct shortcut button to Android Accessibility Settings.",
            "Invokes native MethodChannel 'requestIgnoreBatteryOptimizations' launching android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS.",
            "Provides emergency contact editor, sensor sensitivity sliders (High-G crash threshold, fall threshold), and Decoy Mode toggles."
        ],
        sources="Android PowerManager API, Android Permission Framework.",
        hardware="Battery Management Subsystem, Application processor.",
        apis="permission_handler, android.os.PowerManager, MethodChannel, SharedPreferences.",
        topics="Android Doze Mode Mitigation, OEM Battery Optimization Bypass, Runtime Permission Auditing.",
        files="lib/features/settings/presentation/screens/safety_settings_screen.dart\nandroid/app/src/main/kotlin/com/safecircle/safecircle/MainActivity.kt"
    )

    # ═════════════════════════════════════════════════════════════════════════
    # SAVE DOCUMENT WITH WORD LOCK FALLBACK
    # ═════════════════════════════════════════════════════════════════════════
    try:
        print(f"Saving document to: {output_docx}")
        doc.save(output_docx)
        print("Features Guide generated successfully!")
    except PermissionError:
        alt_docx = os.path.join(base_dir, "SafeCircle_Features_A_to_Z_Complete_Guide_Updated.docx")
        print(f"Warning: {output_docx} is open in Word. Saving to alternate path: {alt_docx}")
        doc.save(alt_docx)
        print("Features Guide generated successfully as Updated version!")

if __name__ == "__main__":
    main()
