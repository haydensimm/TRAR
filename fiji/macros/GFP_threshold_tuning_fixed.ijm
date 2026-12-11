//======================================================
// TEMPORARY: Threshold + particle size tuning macro
// Zebrafish thyroid GFP
//
// Purpose: step through your images and try different FIXED
// lower/upper thresholds and minimum particle sizes, seeing
// the detection update on each image, to decide which
// settings to put into the final macro.
//
// Nothing is saved to your images and no CTCF is calculated.
// At the end the settings you accepted for each image can be
// saved as a small CSV.
//
// Workflow per image:
//   1. Draw the search ROI (same as the original macro).
//   2. Detection is run with the current settings.
//        Blue = search ROI, Red = detected thyroid (combined)
//   3. Change the settings in the dialog and choose
//      "Update preview" as often as you like.
//   4. Choose "Next image" to log the settings for that image.
//
// Thresholds are RAW pixel values (0-255 for 8-bit images,
// 0-65535 for 16-bit). The lower threshold carries over from
// one image to the next, because the point is to find ONE
// value that works for all of them.
//======================================================


// Global variables (needed so helper functions can use them)
var searchShape = "Freehand";
var lowerT = -1;               // current lower threshold
var upperT = -1;               // current upper threshold
var minSize = 10;              // current minimum particle size
var maxSizeStr = "Infinity";   // current maximum particle size
var showFill = false;          // show red threshold fill on image
var sizeUnitOptions = newArray("Calibrated units (as original macro)", "Pixels");
var sizeUnits = "Calibrated units (as original macro)";

// Results of the most recent detection
var numParticles = 0;
var resArea = 0;
var resMean = 0;

// Reference values for the current search ROI
var triLo = 0;                 // what Triangle would pick (reference only)
var roiMin = 0;
var roiMean = 0;
var roiMax = 0;


//------------------------------------------------------
// STARTUP DIALOG
//------------------------------------------------------

Dialog.create("Threshold tuning: start-up");
Dialog.addChoice("Search ROI shape", newArray("Freehand", "Rectangle"), "Freehand");
Dialog.addNumber("Starting minimum particle size", 10);
Dialog.addCheckbox("Auto-contrast display (display only, pixel values unchanged)", true);
Dialog.addMessage(
    "The starting lower threshold is the Triangle value of the first image.\n" +
    "After that, whatever you set carries over to the next image."
);
Dialog.show();

searchShape = Dialog.getChoice();
minSize = Dialog.getNumber();
autoContrast = Dialog.getCheckbox();

inputDir = getDirectory("Choose TIFF image folder");

run("Set Measurements...", "area mean integrated decimal=3");
setOption("BlackBackground", true);
setBackgroundColor(0, 0, 0);

summary = "Image,LowerThreshold,UpperThreshold,MinSize,MaxSize,SizeUnits," +
          "NumParticles,ThyroidArea,ThyroidMean\n";

stopAll = false;
list = getFileList(inputDir);

logText = "THRESHOLD TUNING LOG\n";


//======================================================
// PROCESS IMAGES
//======================================================

for (i = 0; i < list.length && !stopAll; i++) {

    lowerName = toLowerCase(list[i]);

    if (!(endsWith(lowerName, ".tif") || endsWith(lowerName, ".tiff")))
        continue;

    open(inputDir + list[i]);

    if (bitDepth() == 24)
        run("8-bit");

    if (nSlices > 1)
        logText = logText + "Note: " + list[i] + " is a stack; only the current slice is used.\n";

    // Display-only contrast stretch so dim GFP is visible (pixel values unchanged)
    if (autoContrast)
        run("Enhance Contrast", "saturated=0.35");

    // Put the image at the top-left so the dialog can sit beside it
    setLocation(10, 10);

    origID = getImageID();
    origTitle = getTitle();

    // Default upper threshold = top of the bit depth range
    if (upperT < 0) {
        if (bitDepth() == 8)
            upperT = 255;
        else if (bitDepth() == 16)
            upperT = 65535;
        else {
            getStatistics(a0, m0, mn0, mx0);
            upperT = mx0;
        }
    }

    run("Remove Overlay");
    roiManager("Reset");

    needROI = true;
    imageDone = false;

    while (!imageDone) {

        //----------------------------------------------
        // SEARCH ROI
        //----------------------------------------------

        if (needROI) {

            selectImage(origID);
            roiManager("Reset");

            drawROI(
                "Search region (" + searchShape + ")",
                "Draw one " + toLowerCase(searchShape) + " ROI around the thyroid region.\n\n" +
                "Click OK when the search ROI is ready.",
                searchShape
            );

            roiManager("Add");
            roiManager("Select", 0);
            roiManager("Rename", "Search_ROI");
            run("Select None");

            // Park the ROI Manager at the bottom-right so it doesn't cover the image
            selectWindow("ROI Manager");
            setLocation(screenWidth - 300, screenHeight - 450);
            selectImage(origID);

            computeReferenceValues(origID);

            // First image only: start from the Triangle value
            if (lowerT < 0)
                lowerT = round(triLo);

            needROI = false;
        }


        //----------------------------------------------
        // CHECK SETTINGS, THEN DETECT
        //----------------------------------------------

        if (lowerT >= upperT) {
            showMessage(
                "Threshold problem",
                "Lower threshold (" + lowerT + ") must be below the upper threshold (" +
                upperT + ").\nResetting upper threshold to the maximum."
            );
            if (bitDepth() == 8)
                upperT = 255;
            else
                upperT = 65535;
        }

        if (toLowerCase(maxSizeStr) != "infinity" && isNaN(parseFloat(maxSizeStr)))
            maxSizeStr = "Infinity";

        runDetection(origID);


        //----------------------------------------------
        // DIALOG (non-blocking so you can zoom/inspect)
        //----------------------------------------------

        msg =
            "Image: " + origTitle + "\n\n" +
            "Blue = search ROI,  Red = detected thyroid\n\n" +
            "Inside the search ROI:  min " + d2s(roiMin, 0) +
            "   mean " + d2s(roiMean, 1) + "   max " + d2s(roiMax, 0) + "\n" +
            "Triangle would have chosen a lower threshold of " + d2s(triLo, 0) + "\n\n" +
            "CURRENT RESULT:  " + numParticles + " particles,  area " +
            d2s(resArea, 2) + ",  mean " + d2s(resMean, 2);

        actions = newArray(
            "Update preview",
            "Next image (log these settings)",
            "Redraw search ROI - rectangle",
            "Redraw search ROI - freehand",
            "Stop macro (log these settings)"
        );

        // Keep the image in front and put the dialog beside it, not on top of it
        selectImage(origID);
        getLocationAndSize(wx, wy, ww, wh);
        dlgX = wx + ww + 20;
        if (dlgX > screenWidth - 380)
            dlgX = screenWidth - 380;

        Dialog.createNonBlocking("Tune settings: " + origTitle);
        Dialog.setLocation(dlgX, wy);
        Dialog.addMessage(msg);
        Dialog.addNumber("Lower threshold", lowerT, 0, 8, "");
        Dialog.addNumber("Upper threshold", upperT, 0, 8, "");
        Dialog.addNumber("Min particle size", minSize);
        Dialog.addString("Max particle size", maxSizeStr, 10);
        Dialog.addChoice("Size units", sizeUnitOptions, sizeUnits);
        Dialog.addChoice("Action", actions, "Update preview");
        Dialog.addCheckbox("Show threshold fill (red) over whole image", showFill);
        Dialog.show();

        lowerT = Dialog.getNumber();
        upperT = Dialog.getNumber();
        minSize = Dialog.getNumber();
        maxSizeStr = Dialog.getString();
        sizeUnits = Dialog.getChoice();
        action = Dialog.getChoice();
        showFill = Dialog.getCheckbox();


        //----------------------------------------------
        // ACT ON CHOICE
        //----------------------------------------------

        if (startsWith(action, "Update")) {

            // loop again with the new settings

        } else if (startsWith(action, "Redraw")) {

            if (indexOf(action, "rectangle") >= 0)
                searchShape = "Rectangle";
            else
                searchShape = "Freehand";

            needROI = true;

        } else {

            // "Next image" or "Stop macro": re-run so the logged numbers
            // exactly match the settings just entered
            if (lowerT >= upperT) {
                showMessage("Threshold problem", "Lower threshold must be below the upper threshold.");
            } else {

                if (toLowerCase(maxSizeStr) != "infinity" && isNaN(parseFloat(maxSizeStr)))
                    maxSizeStr = "Infinity";

                runDetection(origID);

                // Build CSV row directly. ImageJ macro functions cannot
                // reliably return string values, so avoid csvEscape().
                line =
                    "\"" + origTitle + "\"," +
                    lowerT + "," + upperT + "," +
                    minSize + "," + maxSizeStr + "," +
                    "\"" + sizeUnits + "\"," +
                    numParticles + "," + resArea + "," + resMean;

                summary = summary + line + "\n";

                logText = logText + origTitle + " | lower=" + lowerT + " upper=" + upperT +
                      " minSize=" + minSize + " maxSize=" + maxSizeStr +
                      " (" + sizeUnits + ") | particles=" + numParticles +
                      " area=" + d2s(resArea, 2) + " mean=" + d2s(resMean, 2) + "\n";

                imageDone = true;

                if (startsWith(action, "Stop"))
                    stopAll = true;
            }
        }
    }

    // Close without save prompts
    selectImage(origID);
    run("Remove Overlay");
    resetThreshold();
    setOption("Changes", false);
    close();
    roiManager("Reset");
}


//======================================================
// FINISHED
//======================================================

print(logText);
print("DONE. Copy the settings you settled on into the final macro.");

Dialog.create("Tuning finished");
Dialog.addMessage("Save the logged settings as a CSV?");
Dialog.addCheckbox("Save summary CSV", true);
Dialog.show();

if (Dialog.getCheckbox()) {

    saveDir = getDirectory("Choose folder to save the tuning summary");

    outPath = saveDir + "threshold_tuning_summary.csv";
    n = 2;
    while (File.exists(outPath)) {
        outPath = saveDir + "threshold_tuning_summary_" + n + ".csv";
        n++;
    }

    File.saveString(summary, outPath);
    print("Summary saved to: " + outPath);
}


//======================================================
// HELPER FUNCTIONS
//======================================================

// Apply the fixed threshold inside the search ROI, find particles,
// combine them, measure the combined region and draw the overlays.
// Search ROI must be ROI Manager entry 0.
function runDetection(id) {

    selectImage(id);
    run("Remove Overlay");
    run("Select None");
    resetThreshold();

    // Remove old particle ROIs (keep only the search ROI at index 0)
    while (roiManager("count") > 1) {
        roiManager("Select", roiManager("count") - 1);
        roiManager("Delete");
    }

    // Apply the search ROI and the fixed threshold
    roiManager("Select", 0);
    setThreshold(lowerT, upperT);

    unitFlag = "";
    if (sizeUnits == "Pixels")
        unitFlag = " pixel";

    run(
        "Analyze Particles...",
        "size=" + minSize + "-" + maxSizeStr + unitFlag +
        " circularity=0.00-1.00 show=Nothing add"
    );

    n = roiManager("count") - 1;
    numParticles = n;
    resArea = 0;
    resMean = 0;

    if (n > 0) {

        if (n == 1) {
            roiManager("Select", 1);
        } else {
            idx = newArray(n);
            for (p = 0; p < n; p++)
                idx[p] = p + 1;
            roiManager("Select", idx);
            roiManager("Combine");
        }

        getStatistics(sArea, sMean);
        resArea = sArea;
        resMean = sMean;

        // Red = detected thyroid (current selection)
        run("Add Selection...", "stroke=red width=2");
    }

    // Blue = search ROI
    roiManager("Select", 0);
    run("Add Selection...", "stroke=blue width=2");

    roiManager("Deselect");
    run("Select None");

    if (!showFill)
        resetThreshold();
    else
        setThreshold(lowerT, upperT);

    updateDisplay();
}


// Intensity range inside the ROI, and what Triangle would pick
// (for reference only; the tuning macro uses YOUR threshold).
function computeReferenceValues(id) {

    selectImage(id);
    run("Select None");

    roiManager("Select", 0);
    getStatistics(ra, rm, rmin, rmax);
    roiMean = rm;
    roiMin = rmin;
    roiMax = rmax;
    run("Select None");

    // Same approach as the original macro: black out everything
    // outside the ROI, then run the Triangle method.
    run("Duplicate...", "title=TMP_triangle");
    tmpID = getImageID();

    roiManager("Select", 0);
    setBackgroundColor(0, 0, 0);
    run("Clear Outside");
    run("Select None");

    setAutoThreshold("Triangle dark");
    getThreshold(lo, hi);
    triLo = lo;

    setOption("Changes", false);
    selectImage(tmpID);
    close();

    selectImage(id);
}


// Activate the drawing tool for the requested shape and wait
// until the user has drawn a valid area selection.
function drawROI(title, message, shape) {

    run("Select None");

    if (shape == "Rectangle")
        setTool("rectangle");
    else
        setTool("freehand");

    valid = false;

    while (!valid) {

        waitForUser(title, message);

        t = selectionType();

        // Area types are 0-4 (rect, oval, polygon, freehand, traced) and 9 (composite)
        if ((t >= 0 && t <= 4) || t == 9) {
            valid = true;
        } else {
            showMessage(
                "No valid ROI",
                "No area selection found.\n" +
                "Please draw a " + toLowerCase(shape) + " ROI, then click OK."
            );
        }
    }
}
