/*
 * Test fixture for os/scripts/test-tind-fix.sh. A small, made-up SSDT "LENOVO" "UPEP" with the same shape as the
 * Yoga Slim 7 14APU8's table: \_SB.PEP._DSM with two UUIDs, and in the Modern Standby UUID's function 7 the Notify
 * that tind-fix removes. A decoy function 7 in the other UUID has no Notify. Not Lenovo's code.
 * NOTIFY_HERE, WRONG_PLACE and CASE8_PLACE are replaced by the test (the real line in one of them, or nothing).
 */
DefinitionBlock ("", "SSDT", 2, "LENOVO", "UPEP", 0x00000001)
{
    External (_SB_.PCI0.GPP8.NVME, DeviceObj)

    Scope (\_SB)
    {
        Name (ECMO, Zero)
        Device (PEP)
        {
            Name (_HID, "AMDI0009")
            Method (_DSM, 4, Serialized)
            {
                If ((Arg0 == ToUUID ("e3f32452-febc-43ce-9039-932122d37721")))
                {
                    Switch (ToInteger (Arg2))
                    {
                        Case (0x07)
                        {
                            Return (0x07)
                        }
                        Default
                        {
                            WRONG_PLACE
                            Return (Zero)
                        }
                    }
                }
                ElseIf ((Arg0 == ToUUID ("11e00d56-ce64-47ce-837b-1f898f9aa461")))
                {
                    Switch (ToInteger (Arg2))
                    {
                        Case (0x07)
                        {
                            ECMO = One
                            NOTIFY_HERE
                            Return (Zero)
                        }
                        Case (0x08)
                        {
                            ECMO = Zero
                            CASE8_PLACE
                            Return (Zero)
                        }
                    }
                }

                Return (Buffer (One)
                {
                     0x00
                })
            }
        }
    }
}
