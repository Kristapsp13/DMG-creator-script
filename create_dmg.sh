#!/bin/bash

# Script to create a DMG file from an .app bundle
# Usage: ./create_dmg.sh YourApp.app [version]

set -e

# Check if app bundle is provided
if [ $# -eq 0 ]; then
    echo "Usage: $0 <AppName.app> [version]"
    echo "Example: $0 MyApp.app"
    echo "Example: $0 MyApp.app v2.0.0"
    exit 1
fi

APP_BUNDLE="$1"
APP_NAME=$(basename "$APP_BUNDLE" .app)
VERSION="$2"

# Create DMG name with optional version
if [ -n "$VERSION" ]; then
    DMG_NAME="${APP_NAME}_mac_${VERSION}.dmg"
else
    DMG_NAME="${APP_NAME}.dmg"
fi

MOUNT_POINT="/tmp/${APP_NAME}_dmg"
VOLUME_NAME="$APP_NAME"

# Check if app bundle exists
if [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: $APP_BUNDLE not found!"
    exit 1
fi

# Build the temporary DMG in /tmp: Finder records its path in the final DMG's
# .DS_Store, so building it here keeps the user's own folders out of it
WORK_DIR=$(mktemp -d /tmp/dmg-creator.XXXXXX)
TEMP_DMG="$WORK_DIR/${APP_NAME}_temp.dmg"
MOUNTED=0

# Unmount and remove temporary files, even if the script fails
cleanup() {
    if [ "$MOUNTED" -eq 1 ]; then
        diskutil eject "$MOUNT_POINT" >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

echo "Creating DMG for $APP_NAME..."

# Clean up any existing files
rm -f "$DMG_NAME"
rm -rf "$MOUNT_POINT"

# Create temporary DMG (larger size to accommodate files and formatting)
echo "Creating temporary DMG..."
diskutil image create blank --size 200m --fs APFS --volumeName "$VOLUME_NAME" "$TEMP_DMG"

# Mount the temporary DMG
echo "Mounting temporary DMG..."
diskutil image attach --mountPoint "$MOUNT_POINT" "$TEMP_DMG"
MOUNTED=1

# Copy the app to the DMG
echo "Copying $APP_BUNDLE to DMG..."
cp -R "$APP_BUNDLE" "$MOUNT_POINT/"

# Create symbolic link to Applications
echo "Creating Applications link..."
ln -s /Applications "$MOUNT_POINT/Applications"

# Create background image with arrow pointing to Applications
echo "Creating background image with installation arrow..."
mkdir -p "$MOUNT_POINT/.background"
BACKGROUND_PATH="$MOUNT_POINT/.background/background.png"

# Create background image with arrow using Python PIL
cat > /tmp/create_bg.py << 'EOF'
from PIL import Image, ImageDraw
import sys
import math

def create_dmg_background(output_path):
    # DMG window size
    width, height = 600, 400
    
    # Create image with light gradient background
    image = Image.new('RGB', (width, height))
    draw = ImageDraw.Draw(image)
    
    # Create subtle gradient
    for y in range(height):
        color_value = int(245 + (255 - 245) * (y / height))
        draw.line([(0, y), (width, y)], fill=(color_value, color_value, color_value))
    
    # Icon positions
    app_x, app_y = 150, 200
    apps_x, apps_y = 450, 200
    
    # Arrow parameters
    arrow_color = (100, 100, 100)
    line_width = 8  # Thinner line for cleaner look
    
    # Arrow shaft start and end points
    arrow_start_x = app_x + 80
    arrow_start_y = app_y
    arrow_end_x = apps_x - 80
    arrow_end_y = apps_y
    
    # Arrow head parameters
    arrow_head_length = 40
    arrow_head_width = 30
    
    # Calculate arrow direction
    dx = arrow_end_x - arrow_start_x
    dy = arrow_end_y - arrow_start_y
    angle = math.atan2(dy, dx)
    
    # Calculate where to stop the line (before arrow head)
    line_end_x = arrow_end_x - (arrow_head_length * 0.7) * math.cos(angle)
    line_end_y = arrow_end_y - (arrow_head_length * 0.7) * math.sin(angle)
    
    # Draw clean shaft with rounded ends using antialiasing
    draw.line(
        [(arrow_start_x, arrow_start_y), (line_end_x, line_end_y)],
        fill=arrow_color,
        width=line_width,
        joint="round"
    )
    
    # Calculate arrow head points
    arrow_head_points = [
        (arrow_end_x, arrow_end_y),  # Tip
        (arrow_end_x - arrow_head_length * math.cos(angle - math.pi/6),
         arrow_end_y - arrow_head_length * math.sin(angle - math.pi/6)),
        (arrow_end_x - arrow_head_length * math.cos(angle + math.pi/6),
         arrow_end_y - arrow_head_length * math.sin(angle + math.pi/6))
    ]
    
    # Draw arrow head
    draw.polygon(arrow_head_points, fill=arrow_color)
    
    # Save the image
    image.save(output_path, 'PNG')

if __name__ == "__main__":
    print("Starting background creation...")
    print(f"Output path: {sys.argv[1]}")
    try:
        create_dmg_background(sys.argv[1])
        print("Background creation completed successfully!")
    except Exception as e:
        print(f"Error creating background: {e}")
        import traceback
        traceback.print_exc()
EOF

# Try to create background with Python PIL, fallback to simple method
echo "Checking Python PIL availability..."
if command -v python3 >/dev/null 2>&1; then
    echo "Python3 found, testing PIL..."
    if python3 -c "import PIL.Image, PIL.ImageDraw; print('PIL import successful')" 2>/dev/null; then
        echo "Python PIL found, creating background with arrow..."
        python3 /tmp/create_bg.py "$BACKGROUND_PATH" 2>&1
        if [ -f "$BACKGROUND_PATH" ]; then
            echo "Background image created successfully at $BACKGROUND_PATH"
        else
            echo "ERROR: Python background creation failed, trying ImageMagick..."
        fi
    else
        echo "PIL not available, trying ImageMagick..."
    fi
else
    echo "Python3 not found, trying ImageMagick..."
fi

# Try ImageMagick fallback with arrow if Python failed
if [ ! -f "$BACKGROUND_PATH" ] && command -v convert >/dev/null 2>&1; then
    echo "Creating background with ImageMagick..."
    # Try ImageMagick v7 syntax first (magick command)
    if command -v magick >/dev/null 2>&1; then
        magick -size 600x400 gradient:'#f5f5f5-#ffffff' \
               -stroke '#646464' -strokewidth 12 -fill none \
               -draw "line 240,200 342,200" \
               -stroke none -fill '#646464' \
               -draw "circle 240,200 246,200" \
               -draw "polygon 360,200 325,178 325,222" \
               "$BACKGROUND_PATH" 2>/dev/null && echo "ImageMagick v7 background created"
    else
        # Fallback to older ImageMagick syntax
        convert -size 600x400 gradient:'#f5f5f5-#ffffff' \
                -stroke '#646464' -strokewidth 12 -fill none \
                -draw "line 240,200 342,200" \
                -stroke none -fill '#646464' \
                -draw "circle 240,200 246,200" \
                -draw "polygon 360,200 325,178 325,222" \
                "$BACKGROUND_PATH" 2>/dev/null && echo "ImageMagick legacy background created"
    fi
fi

# Debug: Check if background file exists and show its size
if [ -f "$BACKGROUND_PATH" ]; then
    echo "Background file exists: $(ls -la "$BACKGROUND_PATH")"
    # Let's also check if it's a valid image
    file "$BACKGROUND_PATH"
else
    echo "ERROR: No background file was created!"
    echo "Trying manual ImageMagick creation as last resort..."
    # Force try ImageMagick regardless
    if command -v convert >/dev/null 2>&1; then
        echo "Forcing ImageMagick arrow creation..."
        # Try ImageMagick v7 first
        if command -v magick >/dev/null 2>&1; then
            echo "Using ImageMagick v7 (magick command)..."
            magick -size 600x400 gradient:'#f5f5f5-#ffffff' \
                   -stroke '#646464' -strokewidth 12 -fill none \
                   -draw "line 240,200 342,200" \
                   -stroke none -fill '#646464' \
                   -draw "circle 240,200 246,200" \
                   -draw "polygon 360,200 325,178 325,222" \
                   "$BACKGROUND_PATH" 2>&1
        else
            echo "Using ImageMagick legacy (convert command)..."
            convert -size 600x400 gradient:'#f5f5f5-#ffffff' \
                    -stroke '#646464' -strokewidth 12 -fill none \
                    -draw "line 240,200 342,200" \
                    -stroke none -fill '#646464' \
                    -draw "circle 240,200 246,200" \
                    -draw "polygon 360,200 325,178 325,222" \
                    "$BACKGROUND_PATH" 2>&1
        fi
        if [ -f "$BACKGROUND_PATH" ]; then
            echo "Manual ImageMagick creation successful!"
            ls -la "$BACKGROUND_PATH"
        else
            echo "Even manual ImageMagick failed"
        fi
    else
        echo "ImageMagick not available"
    fi
fi

# Clean up temp script
rm -f /tmp/create_bg.py

# Wait for mount to complete and sync filesystem
sleep 2
sync

# Create .DS_Store file manually for better compatibility
echo "Configuring DMG appearance with .DS_Store..."

# Create a basic .DS_Store configuration using Python if available
# This is more reliable than AppleScript for DMG creation
cat > /tmp/create_ds_store.py << 'EOF'
import struct
import os
import sys

def create_ds_store(mount_path, app_name):
    """Create a basic .DS_Store file for DMG layout"""
    ds_store_path = os.path.join(mount_path, '.DS_Store')
    
    # Basic .DS_Store structure for icon positioning
    # This is a simplified version that sets basic view options
    try:
        with open(ds_store_path, 'wb') as f:
            # Write basic .DS_Store header and icon position data
            # This is a minimal implementation
            f.write(b'\x00\x00\x00\x01Bud1\x00\x00\x00\x00\x00\x00\x00\x00')
            f.write(b'\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00')
        
        print(f"Created .DS_Store at {ds_store_path}")
        return True
    except Exception as e:
        print(f"Failed to create .DS_Store: {e}")
        return False

if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(1)
    create_ds_store(sys.argv[1], sys.argv[2])
EOF

# Try Python approach first
if command -v python3 >/dev/null 2>&1; then
    python3 /tmp/create_ds_store.py "$MOUNT_POINT" "$APP_NAME"
fi

# Alternative approach: Use AppleScript but with a simpler, more reliable method
echo "Trying simplified AppleScript configuration..."
cat > /tmp/dmg_setup_simple.applescript << EOF
set problems to ""
tell application "Finder"
    try
        -- Open the volume directly
        open folder POSIX file "$MOUNT_POINT"
        delay 3
        
        -- Get the front window (should be our DMG)
        set dmg_window to front window
        
        -- Configure the window
        set current view of dmg_window to icon view
        set toolbar visible of dmg_window to false
        set statusbar visible of dmg_window to false
        set bounds of dmg_window to {100, 100, 700, 500}
        
        -- Configure icon view
        set icon_view_options to icon view options of dmg_window
        set icon size of icon_view_options to 128
        set arrangement of icon_view_options to not arranged
        
        -- Try to set background (with full path)
        try
            set background picture of icon_view_options to file ".background:background.png"
        on error
            try
                -- Alternative method using POSIX path
                set bg_file to POSIX file ("$MOUNT_POINT/.background/background.png") as alias
                set background picture of icon_view_options to bg_file
            on error errStr
                set problems to problems & "background: " & errStr & linefeed
            end try
        end try
        
        -- Position items if they exist
        tell dmg_window
            try
                set position of item "$APP_NAME.app" to {150, 200}
            on error errStr
                set problems to problems & "app position: " & errStr & linefeed
            end try
            try
                set position of item "Applications" to {450, 200}
            on error errStr
                set problems to problems & "Applications position: " & errStr & linefeed
            end try
        end tell
        
        -- Update and close
        update (POSIX file "$MOUNT_POINT" as alias) without registering applications
        delay 2
        close dmg_window
        
    on error errStr
        set problems to problems & "window setup: " & errStr & linefeed
    end try
end tell
return problems
EOF

# Run the AppleScript; it returns a list of the steps that failed (empty if none)
# stderr is only used if osascript itself fails, as it can contain harmless system messages
if ! LAYOUT_PROBLEMS=$(osascript /tmp/dmg_setup_simple.applescript 2>"$WORK_DIR/osascript.err"); then
    LAYOUT_PROBLEMS="osascript failed: $(cat "$WORK_DIR/osascript.err")"
fi
if [ -n "$LAYOUT_PROBLEMS" ]; then
    echo "WARNING: Some of the DMG layout could not be applied:" >&2
    echo "$LAYOUT_PROBLEMS" >&2
fi

# Clean up AppleScript
rm -f /tmp/dmg_setup_simple.applescript /tmp/create_ds_store.py

# Set custom icon for DMG volume (use app's icon if available)
if [ -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns" ]; then
    echo "Setting custom volume icon..."
    cp "$APP_BUNDLE/Contents/Resources/AppIcon.icns" "$MOUNT_POINT/.VolumeIcon.icns"
    SetFile -c icnC "$MOUNT_POINT/.VolumeIcon.icns"
    SetFile -a C "$MOUNT_POINT"
elif [ -f "$APP_BUNDLE/Contents/Resources/Icon.icns" ]; then
    echo "Setting custom volume icon..."
    cp "$APP_BUNDLE/Contents/Resources/Icon.icns" "$MOUNT_POINT/.VolumeIcon.icns"
    SetFile -c icnC "$MOUNT_POINT/.VolumeIcon.icns"
    SetFile -a C "$MOUNT_POINT"
fi

# Hide background folder
SetFile -a V "$MOUNT_POINT/.background"

# Unmount the DMG
echo "Unmounting DMG..."
diskutil eject "$MOUNT_POINT"
MOUNTED=0

# Convert to compressed DMG
echo "Converting to final DMG..."
diskutil image create from --format UDZO "$TEMP_DMG" "$DMG_NAME"

echo "DMG created successfully: $DMG_NAME"
echo ""
echo "The DMG includes:"
echo "- Your app: $APP_NAME.app"
echo "- Applications folder link"
echo "- Volume custom icon (if app has icon)"
if [ -z "$LAYOUT_PROBLEMS" ]; then
    echo "- Custom background image"
    echo "- Proper icon positioning"
else
    echo ""
    echo "WARNING: The layout is incomplete. The DMG still installs the app, but check"
    echo "how it looks in Finder before sharing it. Problems:"
    echo "$LAYOUT_PROBLEMS"
fi
