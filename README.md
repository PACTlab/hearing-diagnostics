# Hearing Diagnostics

A repository for data collection and analysis code in the Precision Audiology and Clinical Translation Lab at the University of Pittsburgh.

## Updates

When making updates, change the version in session/gui\_session\_dialog.m

## How it's working 
1 - run `startup.m` 
2 - this will open gui_launcher which has all the buttons for starting a session. Before launching, it will ask about reopening an old session or starting a new one. 

## Measures 

### FPL Probe Calibration 
FPL probe calibration can be reached two ways since it does not require an active subject to run or save. On startup, the session selector dialog box has a button for FPL probe. Once completed, it'll return to this dialog box. Alternatively, if a session is started for a subject, FPL probe calibration can be accessed similarly to other measures from the measure menu. 

Run each of the tubes by selecting the buttons at the top for the corresponding tube that the speaker is on. Adequate runs will result in the button turning green. If there is something poor about the recording, it will be orange. Tubes can be run more than once and each run will play both drivers. Once all tubes are green, the fit button should be run. If the error is low, it will approve it and then hit the save button. 

Cavity temp can be adjusted at the top, but 22 should be appropriate for now. 
The "Start over" button will clear the previous recordings. 