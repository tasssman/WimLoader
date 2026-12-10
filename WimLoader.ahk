#Requires AutoHotkey v2.0
#SingleInstance Force

#Include lib\RunCmd.ahk

defaLocImages := "\\pchw\images"
version := "3.0.3"
updateSource := "\\ntshare\helpdesk\scripts\WinPE_HW\media\sources"
availableUpdate := ""
updateBusy := false
iniName := "wimloader.ini"
imagePath := ""
imagePaths := []
ownedMappings := []

mainGui := Gui(, "WIM Loader " . version)
mainGui.BackColor := "F4F7FB"
mainGui.SetFont("s10", "Segoe UI")

mainGui.SetFont("s10 bold", "Segoe UI")
mainGui.Add("GroupBox", "x24 y24 w570 h270", "1. Select a destination disk")
mainGui.SetFont("s9", "Segoe UI")
mainGui.Add("Text", "x40 y52 w400 h20 c64748B", "The selected disk will be erased during installation.")
UsbShow := mainGui.Add("CheckBox", "x40 y81 w130 h22", "Show USB drives")
diskList := mainGui.Add("ListView", "x40 y114 w538 h122 -Multi", ["Disk", "Model", "Size", "Partition style"])
diskList.ModifyCol(1, 65)
diskList.ModifyCol(2, 190)
diskList.ModifyCol(3, 85)
diskList.ModifyCol(4, 150)
diskStatusText := mainGui.Add("Text", "x40 y248 w250 h20 c64748B", "No destination disk selected")
formatDiskButton := mainGui.Add("Button", "x305 y244 w145 h27 Disabled", "Format selected disk")
formatAllButton := mainGui.Add("Button", "x453 y244 w125 h27", "Format all disks")

mainGui.SetFont("s10 bold", "Segoe UI")
mainGui.Add("GroupBox", "x24 y308 w570 h300", "2. Select a Windows image")
mainGui.SetFont("s9", "Segoe UI")
mainGui.Add("Text", "x40 y337 w360 h20 c64748B", "Choose a WIM file from the image source.")
ChangePathButton := mainGui.Add("Button", "x342 y333 w112 h28", "Change path")
RefreshAllButton := mainGui.Add("Button", "x463 y333 w115 h28", "Refresh all")
imagePathText := mainGui.Add("Edit", "x40 y369 w538 h27 ReadOnly")
imagesList := mainGui.Add("ListBox", "x40 y406 w538 h184")

mainGui.SetFont("s10 bold", "Segoe UI")
mainGui.Add("GroupBox", "x610 y24 w346 h254", "3. Review installation")
mainGui.SetFont("s9", "Segoe UI")
mainGui.Add("Text", "x626 y52 w310 h20 c64748B", "Select a disk and image to review.")
mainGui.Add("Text", "x626 y85 w82 h20 c64748B", "Destination")
reviewDestination := mainGui.Add("Text", "x716 y85 w220 h20", "Not selected")
mainGui.Add("Text", "x626 y116 w82 h20 c64748B", "Model")
reviewModel := mainGui.Add("Text", "x716 y116 w220 h20", "Not selected")
mainGui.Add("Text", "x626 y147 w82 h20 c64748B", "Image")
reviewImage := mainGui.Add("Text", "x716 y147 w220 h34", "Not selected")
mainGui.Add("Text", "x626 y185 w82 h20 c64748B", "Boot mode")
mainGui.Add("DropDownList", "x716 y181 w145 Choose1 Disabled", ["UEFI"])
installButton := mainGui.Add("Button", "x626 y216 w314 h32 Disabled", "Install image")
installStatus := mainGui.Add("Text", "x626 y254 w314 h20 Center c64748B", "Select a disk and image")

mainGui.SetFont("s10 bold", "Segoe UI")
mainGui.Add("GroupBox", "x610 y290 w346 h318", "Activity")
mainGui.SetFont("s9", "Segoe UI")
activityStatus := mainGui.Add("Text", "x626 y317 w230 h20", "Ready")
progressText := mainGui.Add("Text", "x866 y317 w70 h20 Right c64748B", "0%")
activityProgress := mainGui.Add("Progress", "x626 y342 w310 h10", 0)
LogWindow := mainGui.Add("Edit", "x626 y361 w310 h231 ReadOnly Multi")

mainGui.SetFont("s9", "Segoe UI")
footerStatus := mainGui.Add("Text", "x24 y626 w175 h22 c52647A", "No disks or images loaded")
mainGui.Add("Text", "x210 y626 w26 h22 c52647A", "IP:")
ipField := mainGui.Add("Edit", "x236 y626 w388 h22 ReadOnly c52647A BackgroundF4F7FB -Border -E0x200")
footerBrand := mainGui.Add("Text", "x656 y626 w300 h22 Right c64748B", "WinPE-ready  |  WIM Loader")
updateButton := mainGui.Add("Button", "x710 y620 w246 h32 Hidden", "")
updateButton.OnEvent("Click", UpdateApp)

UsbShow.OnEvent("Click", ShowDrivesUsb)
diskList.OnEvent("ItemSelect", DiskSelectionChanged)
formatDiskButton.OnEvent("Click", FormatSelectedDisk)
formatAllButton.OnEvent("Click", FormatAllDisks)
installButton.OnEvent("Click", InstallImage)
ChangePathButton.OnEvent("Click", ChangePath)
RefreshAllButton.OnEvent("Click", RefreshAll)
imagesList.OnEvent("Change", ImageSelectionChanged)
mainGui.OnEvent("Close", CloseApp)
mainGui.Show("w980 h660")
LogToWindow("Main menu was loaded", 1, 1)
listDisk()
IpCheck()
ConnectImageSource(defaLocImages)

IpCheck()
{
    global ipField

    LogToWindow("Loading IPv4 addresses...", 1, 1)
    ipAddress := RunCMD("powershell gwmi Win32_NetworkAdapterConfiguration | Where { $_.IPAddress } | Select -Expand IPAddress | Where { $_ -notlike '*:*' }")
    if (RunCMD.ExitCode != 0) {
        ipField.Value := "Unable to load IPv4 addresses."
        LogToWindow("Could not load IPv4 addresses (exit code " . RunCMD.ExitCode . "): " . Trim(ipAddress), 1, 1)
        return
    }

    ipAddress := Trim(ipAddress, " `t`r`n")
    if (ipAddress = "") {
        ipField.Value := "No IPv4 addresses found."
        LogToWindow("No IPv4 addresses found.", 1, 1)
        return
    }
    ipField.Value := RegExReplace(ipAddress, "\R+", " | ")
    LogToWindow("IPv4 addresses loaded.", 1, 1)
}

listDisk(*)
{
    global UsbShow, diskList, diskStatusText, footerStatus, diskRows, formatDiskButton
    global reviewDestination, reviewModel

    LogToWindow("Listing disks...", 1, 1)
    diskList.Delete()
    formatDiskButton.Enabled := false
    diskRows := []
    UpdateInstallAvailability()
    diskStatusText.Value := "Loading disks..."
    reviewDestination.Value := "Not selected"
    reviewModel.Value := "Not selected"
    footerStatus.Value := "Loading disks..."

    if (UsbShow.Value = 1) {
        diskOutput := RunCMD("powershell Get-Disk | Format-List")
    } else {
        diskOutput := RunCMD("powershell Get-Disk | Where-Object -FilterScript {$_.Bustype -notcontains 'usb'} | Format-List")
    }

    diskOutput := StrReplace(diskOutput, "`r`n")
    pos := 0
    records := []
    while pos := RegExMatch(diskOutput, "UniqueId.*?IsBoot", &record, pos + 1) {
        records.Push(record[])
    }

    for , item in records {
        if !RegExMatch(item, "(UniqueId.*?: )(.*?)(Number)", &uniqueId)
            || !RegExMatch(item, "(Number.*?: )(.*)(Path)", &diskId)
            || !RegExMatch(item, "(Model.*?: )(.*)(Serial)", &model)
            || !RegExMatch(item, "(Size.*?: )(.*)(Allocated)", &size)
            || !RegExMatch(item, "(PartitionStyle.*?: )(.*)(IsReadOnly)", &partitionType) {
            LogToWindow("Could not parse a disk record: " . item, 1, 1)
            continue
        }

        number := Trim(diskId[2])
        modelName := Trim(model[2])
        diskSize := Trim(size[2])
        partitionStyle := Trim(partitionType[2])
        diskRows.Push({Number: number, Model: modelName, UniqueId: Trim(uniqueId[2])})
        diskList.Add(, "Disk " . number, modelName, diskSize, partitionStyle)
    }

    if (diskRows.Length = 0) {
        diskStatusText.Value := "No destination disk selected"
        footerStatus.Value := "No disks found"
        if (Trim(diskOutput) = "") {
            LogToWindow("No disk information was returned.", 1, 1)
        } else if (records.Length = 0) {
            LogToWindow("Could not find disk records in command output: " . Trim(diskOutput), 1, 1)
        }
        return
    }

    diskStatusText.Value := diskRows.Length . " disk(s) found; select a destination disk"
    footerStatus.Value := diskRows.Length . " disk(s) found"
    LogToWindow("Loading disks DONE", 1, 1)
}

ShowDrivesUsb(*)
{
    LogToWindow("Show USB checkbox selected", 1, 1)
    listDisk()
}

DiskSelectionChanged(control, row, selected)
{
    global diskRows, reviewDestination, reviewModel, formatDiskButton

    if !selected {
        if !control.GetNext()
            formatDiskButton.Enabled := false
        UpdateInstallAvailability()
        return
    }

    disk := diskRows[row]
    formatDiskButton.Enabled := true
    reviewDestination.Value := "Disk " . disk.Number
    reviewModel.Value := disk.Model
    UpdateInstallAvailability()
    LogToWindow("Selected destination disk " . disk.Number . ": " . disk.Model, 1, 1)
}

FormatSelectedDisk(*)
{
    global diskList, diskRows, mainGui, updateBusy

    if updateBusy
        return
    row := diskList.GetNext()
    if !row {
        LogToWindow("Select a disk before formatting.", 1, 1)
        return
    }
    disk := diskRows[row]
    if !RegExMatch(disk.Number, "^\d+$") || disk.UniqueId = "" {
        LogToWindow("Cannot format the selected disk: its number or unique ID is invalid.", 1, 1)
        return
    }

    updateBusy := true
    mainGui.Opt("+Disabled")
    try {
        UpdateProgress(0, "Formatting disk " . disk.Number . "...")
        LogToWindow("Formatting disk " . disk.Number . ": " . disk.Model . ".", 1, 1)
        FormatDisk(disk)
        UpdateProgress(100, "Disk formatting completed")
        LogToWindow("Disk " . disk.Number . " formatted successfully.", 1, 1)
    } catch Error as err {
        UpdateProgress(, "Disk formatting failed")
        LogToWindow("Disk formatting failed: " . err.Message, 1, 1)
    } finally {
        try listDisk()
        catch Error as err
            LogToWindow("Could not refresh the disk list: " . err.Message, 1, 1)
        mainGui.Opt("-Disabled")
        updateBusy := false
    }
}

FormatAllDisks(*)
{
    global mainGui, updateBusy

    if updateBusy
        return
    updateBusy := true
    mainGui.Opt("+Disabled")
    try {
        LogToWindow("Finding non-USB disks to format...", 1, 1)
        query := "$ErrorActionPreference = 'Stop'; $all = @(Get-Disk);"
            . " foreach ($disk in $all) { if ([string]::IsNullOrWhiteSpace([string]$disk.BusType) -or $disk.BusType -eq 'Unknown') { throw ('Unknown bus type for disk ' + $disk.Number) } };"
            . " $disks = @($all | Where-Object { $_.BusType -ne 'USB' });"
            . " foreach ($disk in $disks) { if ([string]::IsNullOrWhiteSpace($disk.UniqueId) -or $disk.UniqueId -match '[|\r\n]') { throw ('Invalid unique ID for disk ' + $disk.Number) } };"
            . " foreach ($disk in $disks) { [Console]::WriteLine(('{0}|{1}' -f $disk.Number, $disk.UniqueId)) }"
        output := RunCMD("powershell.exe -NoProfile -NonInteractive -Command `"" . query . "`"")
        if (RunCMD.ExitCode != 0)
            throw Error("Could not enumerate non-USB disks: " . Trim(output))
        disks := []
        numbers := ""
        for line in StrSplit(Trim(output, " `t`r`n"), "`n", "`r") {
            if (line = "")
                continue
            if !RegExMatch(line, "^(\d+)\|(.+)$", &match)
                throw Error("Invalid disk enumeration result: " . line)
            disks.Push({Number: match[1], UniqueId: match[2]})
            numbers .= (numbers = "" ? "" : ", ") . match[1]
        }
        if (disks.Length = 0) {
            LogToWindow("No non-USB disks found to format.", 1, 1)
            return
        }
        result := MsgBox("Erase and format all non-USB disks listed below?`n`nDisk numbers: " . numbers
            . "`n`nAll data on these disks will be lost, including on the WinPE boot disk if it is not USB.",
            "Format all disks", "YesNo Icon! Default2 Owner" . mainGui.Hwnd)
        mainGui.Opt("+Disabled")
        if (result != "Yes") {
            LogToWindow("Formatting all disks canceled.", 1, 1)
            return
        }

        succeeded := 0
        failed := 0
        for disk in disks {
            UpdateProgress(, "Formatting disk " . disk.Number . "...")
            LogToWindow("Formatting disk " . disk.Number . ".", 1, 1)
            try {
                FormatDisk(disk, true)
                succeeded += 1
                LogToWindow("Disk " . disk.Number . " formatted successfully.", 1, 1)
            } catch Error as err {
                failed += 1
                LogToWindow("Disk " . disk.Number . " formatting failed: " . err.Message, 1, 1)
            }
        }
        UpdateProgress(failed = 0 ? 100 : "", failed = 0 ? "All disks formatted" : "Disk formatting completed with errors")
        LogToWindow("Formatting all disks finished: " . succeeded . " succeeded, " . failed . " failed.", 1, 1)
    } catch Error as err {
        UpdateProgress(, "Disk formatting failed")
        LogToWindow("Could not format all disks: " . err.Message, 1, 1)
    } finally {
        try listDisk()
        catch Error as err
            LogToWindow("Could not refresh the disk list: " . err.Message, 1, 1)
        mainGui.Opt("-Disabled")
        updateBusy := false
    }
}

FormatDisk(disk, excludeUsb := false)
{
    static lastDiskPartFinish := 0

    scriptPath := ""
    try {
        if !RegExMatch(disk.Number, "^\d+$") || disk.UniqueId = ""
            throw Error("Cannot format the disk: its number or unique ID is invalid.")

        usedDrives := DriveGetList()
        letter := ""
        Loop Parse "CDEFGHIJKLMNOPQRSTUVWXYZ" {
            if InStr(usedDrives, A_LoopField)
                continue
            remote := Buffer(32768, 0)
            length := remote.Size // 2
            status := DllCall("mpr\WNetGetConnectionW", "str", A_LoopField . ":", "ptr", remote, "uint*", &length, "uint")
            if (status = 2250) {
                letter := A_LoopField
                break
            }
            if (status != 0 && status != 1201)
                throw Error("Could not check drive " . A_LoopField . ": (Windows error " . status . ").")
        }
        if (letter = "")
            throw Error("No free drive letter is available for disk formatting.")

        tempName := Buffer(520, 0)
        if !DllCall("Kernel32\GetTempFileNameW", "str", A_Temp, "str", "wld", "uint", 0, "ptr", tempName, "uint")
            throw OSError(A_LastError, , "Could not create the disk formatting script.")
        scriptPath := StrGet(tempName)
        FileMove(scriptPath, scriptPath . ".ps1")
        scriptPath .= ".ps1"
        expectedId := StrReplace(disk.UniqueId, "'", "''")
        script :=
        (
            "$ErrorActionPreference = 'Stop'
            try {
                $number = " . disk.Number . "
                $expectedId = '" . expectedId . "'
                $disk = Get-Disk -Number $number -ErrorAction Stop
                if ([string]::IsNullOrWhiteSpace($disk.UniqueId) -or $disk.UniqueId -cne $expectedId) {
                    throw 'The selected disk identity changed; formatting was canceled.'
                }
                if (" . (excludeUsb ? "[string]::IsNullOrWhiteSpace([string]$disk.BusType) -or $disk.BusType -eq 'Unknown' -or $disk.BusType -eq 'USB'" : "$false") . ") {
                    throw 'The disk is USB or its bus type is unknown; formatting was canceled.'
                }
            } catch {
                [Console]::Error.WriteLine($_.Exception.Message)
                exit 1
            }"
        )
        FileAppend(script, scriptPath, "UTF-8")

        if lastDiskPartFinish {
            remaining := 15000 - (A_TickCount - lastDiskPartFinish)
            if (remaining > 0)
                Sleep(remaining)
        }
        RunCMD('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' . scriptPath . '"',,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("Disk identity or bus type verification failed (exit code " . RunCMD.ExitCode . ").")

        FileDelete(scriptPath)
        script :=
        (
            "select disk " . disk.Number . "
            clean
            convert gpt
            create partition primary
            format quick fs=ntfs
            assign letter=" . letter . "
            exit"
        )
        FileAppend(script, scriptPath, "CP0")
        try {
            RunCMD('diskpart.exe /s "' . scriptPath . '"',,, ProcessCommandOutput)
        } finally {
            lastDiskPartFinish := A_TickCount
        }
        if (RunCMD.ExitCode != 0)
            throw Error("Disk formatting failed (DiskPart exit code " . RunCMD.ExitCode . "). The disk may have been partially modified; inspect it before retrying.")
        if !DirExist(letter . ":\")
            throw Error("The drive assigned by DiskPart is not accessible: " . letter . ":\. The disk may have been partially modified; inspect it before retrying.")
    } finally {
        if (scriptPath != "") {
            try FileDelete(scriptPath)
            catch Error as err
                LogToWindow("Could not remove temporary formatting script: " . err.Message, 1, 1)
        }
    }
}

ConnectImageSource(path)
{
    global imagePath, imagePathText, imagesList, imagePaths, reviewImage

    path := RTrim(Trim(path), "\")
    if RegExMatch(path, "i)^[a-z]:$")
        path .= "\"
    if (path = "") {
        LogToWindow("Image source path is empty.", 1, 1)
        return false
    }

    if !DirExist(path) {
        if !RegExMatch(path, "^\\\\[^\\]+\\[^\\]+(?:\\.*)?$") {
            LogToWindow("Image source is not accessible: " . path, 1, 1)
            return false
        }
        if !ShowNetworkLogin(path)
            return false
    }

    imagePath := path
    imagePathText.Value := path
    imagesList.Delete()
    imagePaths := []
    UpdateInstallAvailability()
    reviewImage.Value := "Not selected"
    CheckForUpdate()
    loadingImages(path)
    return true
}

loadingImages(path)
{
    global imagesList, imagePaths

    LogToWindow("Loading images...", 1, 1)
    imagesList.Delete()
    imagePaths := []
    UpdateInstallAvailability()
    Loop Files RTrim(path, "\") . "\*.wim" {
        imagePaths.Push(A_LoopFileFullPath)
        imagesList.Add([A_LoopFileName])
    }
    LogToWindow("Loading images DONE. Current path: " . path, 1, 1)
}

ChangePath(*)
{
    global mainGui, imagePath, defaLocImages

    currentPath := imagePath != "" ? imagePath : defaLocImages
    pathGui := Gui("+Owner" . mainGui.Hwnd, "Enter new path for WIMs")
    pathGui.BackColor := "F4F7FB"
    pathGui.SetFont("s9", "Segoe UI")
    pathGui.Add("Text", "x16 y18 w440 h20 c64748B", "WIMs Path:")
    pathEdit := pathGui.Add("Edit", "x16 y46 w440 h26", currentPath)
    okButton := pathGui.Add("Button", "x268 y94 w90 h28 Default", "OK")
    cancelButton := pathGui.Add("Button", "x366 y94 w90 h28", "Cancel")

    okButton.OnEvent("Click", Submit)
    cancelButton.OnEvent("Click", Cancel)
    pathGui.OnEvent("Close", Cancel)
    pathGui.OnEvent("Escape", Cancel)
    mainGui.Opt("+Disabled")
    pathGui.Show("w472 h138")
    pathEdit.Focus()
    SendMessage(0xB1, 0, -1, pathEdit)

    Submit(*)
    {
        newPath := pathEdit.Value
        pathGui.Destroy()
        mainGui.Opt("-Disabled")
        mainGui.Show()
        ConnectImageSource(newPath)
    }

    Cancel(*)
    {
        pathGui.Destroy()
        mainGui.Opt("-Disabled")
        mainGui.Show()
        LogToWindow("Image path change canceled.", 1, 1)
    }
}

RefreshAll(*)
{
    global imagePath, defaLocImages, updateBusy

    if updateBusy {
        LogToWindow("Cannot refresh while another operation is in progress.", 1, 1)
        return
    }

    LogToWindow("Refreshing network, disks, and images...", 1, 1)
    LogToWindow("Renewing IP addresses...", 1, 1)
    RunCMD("ipconfig.exe /renew",,, ProcessCommandOutput)
    if (RunCMD.ExitCode != 0)
        LogToWindow("IP address renewal failed (exit code " . RunCMD.ExitCode . ").", 1, 1)

    IpCheck()
    listDisk()
    path := imagePath != "" ? imagePath : defaLocImages
    ConnectImageSource(path)
}

ImageSelectionChanged(control, *)
{
    global reviewImage

    reviewImage.Value := control.Text != "" ? control.Text : "Not selected"
    UpdateInstallAvailability()
}

UpdateInstallAvailability()
{
    global diskList, imagesList, installButton, installStatus

    ready := diskList.GetNext() && imagesList.Text != ""
    installButton.Enabled := ready
    installStatus.Value := ready ? "Ready to install (UEFI)" : "Select a disk and image"
}

InstallImage(*)
{
    global diskList, diskRows, imagesList, imagePaths, mainGui, updateBusy
    global UsbShow, formatDiskButton, formatAllButton, ChangePathButton, RefreshAllButton, installButton, updateButton

    if updateBusy
        return
    row := diskList.GetNext()
    imageRow := imagesList.Value
    image := imageRow > 0 && imageRow <= imagePaths.Length ? imagePaths[imageRow] : ""
    if !row || image = "" {
        LogToWindow("Select a disk and image before installing.", 1, 1)
        return
    }
    disk := diskRows[row]
    if !RegExMatch(disk.Number, "^\d+$") || disk.UniqueId = "" {
        LogToWindow("Cannot install: the selected disk number or unique ID is invalid.", 1, 1)
        return
    }

    updateBusy := true
    mainGui.Opt("+Disabled")
    scriptPath := ""
    controlStates := []
    try {
        for control in [UsbShow, diskList, formatDiskButton, formatAllButton, ChangePathButton, RefreshAllButton, imagesList, installButton, updateButton] {
            controlStates.Push({Control: control, Enabled: control.Enabled})
            control.Enabled := false
        }
        UpdateProgress(0, "Preparing installation...")
        LogToWindow("Installing " . image . " to disk " . disk.Number . ": " . disk.Model . " (UEFI).", 1, 1)
        isWinPE := false
        Loop Reg "HKLM\SYSTEM\CurrentControlSet\Control", "K" {
            if (A_LoopRegName = "MiniNT") {
                isWinPE := true
                break
            }
        }
        if !isWinPE
            throw Error("Image installation is only available in WinPE.")
        for tool in ["dism.exe", "diskpart.exe", "bcdboot.exe", "wpeutil.exe"] {
            if !FileExist(A_WinDir . "\System32\" . tool)
                throw Error("Required installation tool is missing: " . tool)
        }
        if !FileExist(image)
            throw Error("The selected WIM file is not accessible.")
        if RegExMatch(image, "i)^([a-z]):\\", &sourceDrive) {
            drive := StrUpper(sourceDrive[1])
            if (DriveGetType(drive . ":\") != "Network") {
                sourceDisk := RunCMD("powershell.exe -NoProfile -NonInteractive -Command `"$ErrorActionPreference = 'Stop'; (Get-Partition -DriveLetter '" . drive . "').DiskNumber`"")
                if (RunCMD.ExitCode != 0 || !RegExMatch(Trim(sourceDisk), "^\d+$"))
                    throw Error("Could not identify the disk containing the selected image: " . Trim(sourceDisk))
                if (Trim(sourceDisk) = disk.Number)
                    throw Error("The selected image is on the disk that would be erased.")
            }
        } else if !RegExMatch(image, "^\\\\[^\\]+\\[^\\]+\\")
            throw Error("The image path must be an absolute drive or UNC path.")

        letters := []
        usedDrives := DriveGetList()
        Loop Parse "KLMNOPQRSTU" {
            if InStr(usedDrives, A_LoopField)
                continue
            remote := Buffer(32768, 0)
            length := remote.Size // 2
            status := DllCall("mpr\WNetGetConnectionW", "str", A_LoopField . ":", "ptr", remote, "uint*", &length, "uint")
            if (status = 2250)
                letters.Push(A_LoopField)
            else if (status != 0 && status != 1201)
                throw Error("Could not check drive " . A_LoopField . ": (Windows error " . status . ").")
            if (letters.Length = 2)
                break
        }
        if (letters.Length < 2)
            throw Error("Two free drive letters between K: and U: are required for installation.")

        UpdateProgress(, "Checking WIM index...")
        LogToWindow("Checking WIM index 1...", 1, 1)
        RunCMD('dism.exe /Get-WimInfo /WimFile:"' . image . '" /Index:1',,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("WIM validation failed (DISM exit code " . RunCMD.ExitCode . ").")
        identity := RunCMD("powershell.exe -NoProfile -NonInteractive -Command `"$ErrorActionPreference = 'Stop'; [Console]::WriteLine((Get-Disk -Number " . disk.Number . ").UniqueId)`"")
        if (RunCMD.ExitCode != 0 || StrCompare(Trim(identity, " `t`r`n"), disk.UniqueId, true) != 0)
            throw Error("The selected disk identity could not be verified; installation was canceled. " . Trim(identity))

        tempName := Buffer(520, 0)
        if !DllCall("Kernel32\GetTempFileNameW", "str", A_Temp, "str", "wld", "uint", 0, "ptr", tempName, "uint")
            throw OSError(A_LastError, , "Could not create the DiskPart script.")
        scriptPath := StrGet(tempName)
        script :=
        (
            "select disk " . disk.Number . "
            clean
            convert gpt
            create partition efi size=260
            format quick fs=fat32 label=System
            assign letter=" . letters[1] . "
            create partition msr size=16
            create partition primary
            format quick fs=ntfs label=Windows
            assign letter=" . letters[2] . "
            exit"
        )
        FileAppend(script, scriptPath, "CP0")
        UpdateProgress(, "Preparing UEFI partitions...")
        LogToWindow("Preparing UEFI partitions with DiskPart...", 1, 1)
        RunCMD('diskpart.exe /s "' . scriptPath . '"',,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("DiskPart failed (exit code " . RunCMD.ExitCode . ").")

        for letter in letters {
            if !DirExist(letter . ":\")
                throw Error("The drive assigned by DiskPart is not accessible: " . letter . ":\")
        }

        UpdateProgress(0, "Applying Windows image...")
        LogToWindow("Applying Windows image...", 1, 1)
        RunCMD('dism.exe /Apply-Image /ImageFile:"' . image . '" /Index:1 /ApplyDir:' . letters[2] . ':\ /NoRpFix',,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("Image application failed (DISM exit code " . RunCMD.ExitCode . ").")
        UpdateProgress(, "Configuring boot files...")
        LogToWindow("Configuring UEFI boot files...", 1, 1)
        RunCMD('bcdboot.exe "' . letters[2] . ':\Windows" /s ' . letters[1] . ': /f UEFI',,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("Boot configuration failed (BCDBoot exit code " . RunCMD.ExitCode . ").")
        UpdateProgress(100, "Installation completed")
        LogToWindow("Installation completed. Restarting WinPE...", 1, 1)
        RunCMD("wpeutil.exe Reboot",,, ProcessCommandOutput)
        if (RunCMD.ExitCode != 0)
            throw Error("Restart failed (Wpeutil exit code " . RunCMD.ExitCode . ").")
    } catch Error as err {
        UpdateProgress(, "Installation failed")
        LogToWindow("Image installation failed: " . err.Message . " The disk may have been modified; inspect it before retrying.", 1, 1)
    } finally {
        if (scriptPath != "") {
            try FileDelete(scriptPath)
            catch Error as err
                LogToWindow("Could not remove temporary installation script: " . err.Message, 1, 1)
        }
        for state in controlStates
            state.Control.Enabled := state.Enabled
        try listDisk()
        catch Error as err
            LogToWindow("Could not refresh the disk list: " . err.Message, 1, 1)
        mainGui.Opt("-Disabled")
        updateBusy := false
    }
}

GetSettingsPath()
{
    global iniName

    bootLoc := RegRead("HKLM\SYSTEM\ControlSet001\Control", "PEBootRamdiskSourceDrive", "")
    if !RegExMatch(bootLoc, "i)^[a-z]:\\?$") || (StrUpper(SubStr(bootLoc, 1, 1)) = "X")
        return ""
    return RTrim(bootLoc, "\") . "\" . iniName
}

ShowNetworkLogin(path, title := "Connect to image source", assignDrive := true)
{
    global mainGui, ownedMappings

    settingsPath := GetSettingsPath()
    savedUser := ""
    if (settingsPath != "")
        savedUser := IniRead(settingsPath, "Network", "User", "")

    loginGui := Gui("+Owner" . mainGui.Hwnd, title)
    loginGui.SetFont("s9", "Segoe UI")
    loginGui.Add("Text", "x16 y16 w360 h36", "Source: " . path)
    loginGui.Add("Text", "x16 y59 w90 h20", "User")
    userEdit := loginGui.Add("Edit", "x110 y56 w266 h24", savedUser)
    loginGui.Add("Text", "x16 y94 w90 h20", "Password")
    passwordEdit := loginGui.Add("Edit", "x110 y91 w266 h24 Password")
    loginMessage := loginGui.Add("Text", "x16 y128 w360 h60 cA32626", "")
    connectButton := loginGui.Add("Button", "x286 y200 w90 h28 Default", "Connect")
    cancelButton := loginGui.Add("Button", "x188 y200 w90 h28", "Cancel")
    connected := false
    waitingForAcknowledgement := false

    connectButton.OnEvent("Click", Connect)
    cancelButton.OnEvent("Click", Cancel)
    loginGui.OnEvent("Close", Cancel)
    mainGui.Opt("+Disabled")
    loginGui.Show("w392 h244")
    WinWaitClose("ahk_id " . loginGui.Hwnd)
    mainGui.Opt("-Disabled")
    mainGui.Show()
    return connected

    Connect(*)
    {
        if waitingForAcknowledgement {
            loginGui.Destroy()
            return
        }

        username := Trim(userEdit.Value)
        password := passwordEdit.Value
        if (username = "" || password = "") {
            loginMessage.Value := "Enter a user name and password."
            return
        }

        connectButton.Enabled := false
        result := ConnectNetworkShare(path, username, password, assignDrive)
        if (result.Error = "" && assignDrive)
            ConnectUpdateSource(username, password)
        password := ""
        passwordEdit.Value := ""
        connectButton.Enabled := true
        if (result.Error != "") {
            loginMessage.Value := result.Error
            return
        }

        ownedMappings.Push({Letter: result.Letter, Share: result.Share})
        connected := true
        if (settingsPath = "") {
            loginMessage.Value := "Connected, but the user name could not be saved: the WinPE source drive is unavailable."
            waitingForAcknowledgement := true
            connectButton.Text := "Continue"
            cancelButton.Enabled := false
            return
        }
        try {
            IniWrite(username, settingsPath, "Network", "User")
        } catch Error as err {
            LogToWindow("Could not save the network user name: " . err.Message, 1, 1)
            loginMessage.Value := "Connected, but the user name could not be saved to the WinPE source drive."
            waitingForAcknowledgement := true
            connectButton.Text := "Continue"
            cancelButton.Enabled := false
            return
        }
        loginGui.Destroy()
    }

    Cancel(*)
    {
        if !connected
            LogToWindow("Network connection canceled: " . path, 1, 1)
        loginGui.Destroy()
    }
}

ConnectUpdateSource(username, password)
{
    global updateSource, ownedMappings

    try {
        if DirExist(updateSource)
            return
        result := ConnectNetworkShare(updateSource, username, password, false)
        if (result.Error != "")
            throw Error(result.Error)
        ownedMappings.Push({Letter: result.Letter, Share: result.Share})
    } catch Error as err {
        LogToWindow("Could not connect to the update source: " . err.Message, 1, 1)
    }
}

ConnectNetworkShare(path, username, password, assignDrive := true)
{
    global ownedMappings

    if !RegExMatch(path, "^(\\\\[^\\]+\\[^\\]+)", &match)
        return {Error: "Enter a valid network share path."}
    share := match[1]
    letter := ""
    if assignDrive {
        drives := DriveGetList()
        Loop Parse "KLMNOPQRSTU" {
            if InStr(drives, A_LoopField)
                continue
            candidate := A_LoopField . ":"
            remote := Buffer(32768, 0)
            length := remote.Size // 2
            status := DllCall("mpr\WNetGetConnectionW", "str", candidate, "ptr", remote, "uint*", &length, "uint")
            if (status = 2250) {
                letter := candidate
                break
            }
            if (status != 0 && status != 1201)
                return {Error: "Could not check drive " . candidate . " (Windows error " . status . ")."}
        }
        if (letter = "")
            return {Error: "No free drive letter is available between K: and U:."}
    }

    resource := Buffer(16 + 4 * A_PtrSize, 0)
    NumPut("uint", 1, resource, 4)
    NumPut("ptr", assignDrive ? StrPtr(letter) : 0, resource, 16)
    NumPut("ptr", StrPtr(share), resource, 16 + A_PtrSize)
    status := DllCall("mpr\WNetAddConnection2W", "ptr", resource, "str", password, "str", username, "uint", 4, "uint")
    if (status != 0)
        return {Error: "Connection failed (Windows error " . status . "). Check the credentials and network connection."}

    if !DirExist(path) {
        if !DisconnectOwnedMapping(letter, share)
            ownedMappings.Push({Letter: letter, Share: share})
        return {Error: "Connected to the share, but the requested folder is not accessible."}
    }
    LogToWindow("Connected network share: " . share . (letter != "" ? " (" . letter . ")" : " (UNC)") . ".", 1, 1)
    return {Error: "", Letter: letter, Share: share}
}

DisconnectOwnedMapping(letter, share)
{
    if (letter != "") {
        remote := Buffer(32768, 0)
        length := remote.Size // 2
        status := DllCall("mpr\WNetGetConnectionW", "str", letter, "ptr", remote, "uint*", &length, "uint")
        if (status = 2250)
            return true
        if (status != 0) {
            LogToWindow("Could not check mapping " . letter . " (Windows error " . status . ").", 1, 1)
            return false
        }
        if (StrCompare(RTrim(StrGet(remote), "\"), RTrim(share, "\"), false) != 0) {
            LogToWindow("Mapping " . letter . " has changed; leaving it connected.", 1, 1)
            return true
        }
    }

    connection := letter != "" ? letter : share
    status := DllCall("mpr\WNetCancelConnection2W", "str", connection, "uint", 0, "int", false, "uint")
    if (status != 0 && status != 2250) {
        LogToWindow("Could not disconnect " . connection . " (Windows error " . status . ").", 1, 1)
        return false
    }
    LogToWindow("Disconnected network connection " . connection . ".", 1, 1)
    return true
}

CloseApp(*)
{
    global ownedMappings, updateBusy

    if updateBusy {
        LogToWindow("An update operation is in progress; wait before closing.", 1, 1)
        return
    }

    remaining := []
    for mapping in ownedMappings {
        if !DisconnectOwnedMapping(mapping.Letter, mapping.Share)
            remaining.Push(mapping)
    }
    ownedMappings := remaining
    if (ownedMappings.Length > 0) {
        LogToWindow("Some image source mappings could not be disconnected; close the application again to retry.", 1, 1)
        return
    }
    ExitApp()
}

CheckForUpdate(*)
{
    global updateSource, version, availableUpdate, updateButton, footerBrand, updateBusy

    if updateBusy
        return
    availableUpdate := ""
    updateButton.Visible := false
    footerBrand.Visible := true
    updateBusy := true
    try {
        LogToWindow("Checking for a WinPE update...", 1, 1)
        if !DirExist(updateSource) && !ShowNetworkLogin(updateSource, "Connect to update source", false) {
            LogToWindow("Update check canceled.", 1, 1)
            return
        }
        if !DirExist(updateSource)
            throw Error("The update source is not accessible: " . updateSource)
        manifest := ReadUpdateManifest(updateSource)
        if (VerCompare(manifest.Version, version) <= 0) {
            LogToWindow("No newer WinPE image found. Current WimLoader version: " . version . ".", 1, 1)
            return
        }
        if !FileExist(updateSource . "\boot.wim")
            throw Error("The update source does not contain boot.wim.")
        availableUpdate := manifest
        updateButton.Text := "Update to " . manifest.Version
        footerBrand.Visible := false
        updateButton.Visible := true
        LogToWindow("WinPE image with WimLoader " . manifest.Version . " is available. Click " . updateButton.Text . " to install.", 1, 1)
    } catch Error as err {
        LogToWindow("Update check failed: " . err.Message, 1, 1)
    } finally {
        updateBusy := false
    }
}

ReadUpdateManifest(source)
{
    manifestPath := source . "\winpe-update.ini"
    if !FileExist(manifestPath)
        throw Error("Update manifest is missing: " . manifestPath)
    updateVersion := IniRead(manifestPath, "WinPE", "Version", "")
    hash := IniRead(manifestPath, "WinPE", "SHA256", "")
    if !RegExMatch(updateVersion, "^\d+\.\d+\.\d+(?:\.\d+)?$")
        throw Error("The update manifest contains an invalid Version.")
    if !RegExMatch(hash, "i)^[0-9a-f]{64}$")
        throw Error("The update manifest contains an invalid SHA256.")
    return {Version: updateVersion, SHA256: StrUpper(hash)}
}

GetUpdateTarget()
{
    isWinPE := false
    Loop Reg "HKLM\SYSTEM\CurrentControlSet\Control", "K" {
        if (A_LoopRegName = "MiniNT") {
            isWinPE := true
            break
        }
    }
    if !isWinPE
        throw Error("WinPE updates can only be installed from WinPE.")
    settingsPath := GetSettingsPath()
    if (settingsPath = "")
        throw Error("The WinPE boot source drive could not be identified; X: will not be used.")
    SplitPath(settingsPath,, &root)
    target := root . "\sources\boot.wim"
    if !FileExist(target)
        throw Error("The boot source drive does not contain sources\boot.wim.")
    return target
}

GetImageHash(path)
{
    quotedPath := StrReplace(path, "'", "''")
    output := RunCMD("powershell -NoProfile -Command `"$ErrorActionPreference = 'Stop'; (Get-FileHash -LiteralPath '"
        . quotedPath . "' -Algorithm SHA256).Hash`"")
    if (RunCMD.ExitCode != 0)
        throw Error("SHA-256 calculation failed (exit code " . RunCMD.ExitCode . "): " . Trim(output))
    hash := Trim(output, " `t`r`n")
    if !RegExMatch(hash, "i)^[0-9a-f]{64}$")
        throw Error("SHA-256 calculation returned an invalid result.")
    return StrUpper(hash)
}

UpdateApp(*)
{
    global mainGui, updateSource, availableUpdate, updateBusy, updateButton, footerBrand

    if updateBusy
        return
    if !IsObject(availableUpdate) {
        LogToWindow("Check for an available update before installing.", 1, 1)
        return
    }
    updateBusy := true
    mainGui.Opt("+Disabled")
    updateButton.Enabled := false
    try {
        UpdateProgress(0, "Preparing WinPE update...")
        target := GetUpdateTarget()
        InstallBootImage(updateSource, target, availableUpdate)
        availableUpdate := ""
        updateButton.Visible := false
        footerBrand.Visible := true
        UpdateProgress(100, "WinPE update completed")
        LogToWindow("WinPE update completed. Restart to use the updated WimLoader.", 1, 1)
    } catch Error as err {
        UpdateProgress(, "WinPE update failed")
        LogToWindow("WinPE update failed: " . err.Message, 1, 1)
    } finally {
        updateBusy := false
        mainGui.Opt("-Disabled")
        updateButton.Enabled := true
    }
}

InstallBootImage(source, target, expected)
{
    manifest := ReadUpdateManifest(source)
    if (manifest.Version != expected.Version || manifest.SHA256 != expected.SHA256)
        throw Error("The published update changed; check for updates again.")
    SplitPath(target,, &targetDir,,, &targetDrive)
    stagingDir := targetDir . "\.wimloader-update"
    stagedImage := stagingDir . "\boot.wim"
    size := FileGetSize(source . "\boot.wim")
    if (size = 0)
        throw Error("The published boot.wim is empty.")
    if (DriveGetFileSystem(targetDrive) = "FAT32" && size > 4294967295)
        throw Error("The image exceeds the FAT32 file size limit.")
    if FileExist(stagedImage)
        FileDelete(stagedImage)
    if (DriveGetSpaceFree(targetDrive) * 1048576 < size + 1048576)
        throw Error("Not enough free space for the new image and temporary files. The current boot.wim has not been changed.")

    DirCreate(stagingDir)
    preserveStaging := false
    try {
        UpdateProgress(0, "Copying WinPE image...")
        LogToWindow("Copying WinPE image. Please wait...", 1, 1)
        RunCMD('robocopy "' . source . '" "' . stagingDir . '" boot.wim /COPY:DAT /R:0 /W:0 /J',,, ProcessCommandOutput)
        if (RunCMD.ExitCode >= 8)
            throw Error("Robocopy failed with exit code " . RunCMD.ExitCode . ".")
        if !FileExist(stagedImage) || FileGetSize(stagedImage) != size
            throw Error("The copied image has an unexpected size.")
        UpdateProgress(, "Verifying image SHA-256...")
        LogToWindow("Verifying the image SHA-256...", 1, 1)
        if (GetImageHash(stagedImage) != expected.SHA256)
            throw Error("The copied image SHA-256 does not match the manifest.")
        currentManifest := ReadUpdateManifest(source)
        if (currentManifest.Version != expected.Version || currentManifest.SHA256 != expected.SHA256)
            throw Error("The published update changed during copying; check again.")
        UpdateProgress(, "Replacing boot image...")
        preserveStaging := true
        if !DllCall("Kernel32\ReplaceFileW", "str", target, "str", stagedImage, "ptr", 0,
            "uint", 0, "ptr", 0, "ptr", 0, "int") {
            errorCode := A_LastError
            throw Error("Image replacement failed (Windows error " . errorCode
                . "). Do not reboot until the boot image is checked. Inspect " . target . " and " . stagingDir . " before retrying.")
        }
        preserveStaging := false
        LogToWindow("Boot image replaced without creating a backup.", 1, 1)
    } finally {
        if !preserveStaging {
            try {
                if FileExist(stagedImage)
                    FileDelete(stagedImage)
                DirDelete(stagingDir)
            } catch Error as err {
                LogToWindow("Could not remove update staging files: " . err.Message, 1, 1)
            }
        }
    }
}

UpdateProgress(percent := "", status := "")
{
    global activityProgress, progressText, activityStatus

    if (percent != "" && (!IsNumber(percent) || percent < 0 || percent > 100))
        throw ValueError("Progress must be a number between 0 and 100.")
    value := percent = "" ? 0 : Floor(percent)
    text := percent = "" ? "" : value . "%"
    if (activityProgress.Value != value)
        activityProgress.Value := value
    if (progressText.Value != text)
        progressText.Value := text
    if (status != "" && activityStatus.Value != status)
        activityStatus.Value := status
}

ProcessCommandOutput(line, *)
{
    if RegExMatch(line, "^\s*$")
        return ""
    if RegExMatch(line, "^\s*(?:\[[=.\s]*(\d+(?:[.,]\d+)?)\s*%[=.\s]*\]|(\d+(?:[.,]\d+)?)\s*%)\s*$", &match) {
        percent := StrReplace(match[1] != "" ? match[1] : match[2], ",", ".") + 0
        if (percent >= 0 && percent <= 100) {
            UpdateProgress(percent)
            return ""
        }
    }
    LogToWindow(line, 1, 1)
    return ""
}

LogToWindow(message, timeLine := 0, CR := 0, onlyLog := 0)
{
    global LogWindow

    enterNum := ""
    if CR > 0 {
        Loop CR {
            enterNum := "`r`n" . enterNum
        }
    }

    if timeLine = 1 {
        time := FormatTime(, "HH:mm:ss")
        message := time . ": " . message . enterNum
    } else {
        message := message . enterNum
    }

    logTime := FormatTime(, "yyyy-MM-dd_hh:mm:ss")
    fileLog := A_ScriptDir . "\log.txt"
    FileAppend("[" . logTime . "]" . " " . message, fileLog)

    if (onlyLog = 0) {
        SendMessage(0xB1, -2, -1, LogWindow)
        SendMessage(0xC2, 0, StrPtr(message), LogWindow)
    }
}
