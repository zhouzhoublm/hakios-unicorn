/** @file
  XnuLoader: start the HakiOS XNU loader from the "XNUP" payload the boot shim left in RAM.

  mayfly (the Xiaomi 12S port this follows) wired this into BootManagerLib's
  PlatformBootManagerUnableToBoot() and published the header and the .inf line; the implementation
  itself was left out, so this one is written from XnuLoader.h: the payload is a header (magic
  "XNUP", size) followed by entries (name[16], size, reserved, data padded to 16), and the
  "loader.efi" entry is a UEFI application that gets LoadImage'd from its in-memory buffer and
  started. Everything else the payload carries -- kernel, ramdisk, cmdline, the "usb" entry that
  makes the loader stay resident -- the loader reads itself.
**/

#include <Uefi.h>
#include <Library/BaseLib.h>
#include <Library/BaseMemoryLib.h>
#include <Library/DebugLib.h>
#include <Library/UefiBootServicesTableLib.h>
#include <Library/UefiLib.h>

#include "XnuLoader.h"

//
// The build passes XNU_PAYLOAD_BASE in the DSC BuildOptions (mayfly and unicorn both 0xB0000000, in
// the "Kernel" region of the platform memory map; 0xF0000000, the header's default, collides with
// the waipio TZ apps carve-out). The header provides the default; if the DSC line is lost the
// payload simply is not where this looks, and UnableToBoot resets the phone to Android.
//

EFI_STATUS
XnuLoaderStartPayload (
  VOID
  )
{
  XNU_PAYLOAD_HEADER  *Header;
  XNU_PAYLOAD_ENTRY   *Entry;
  UINT8               *End;
  EFI_HANDLE          Image;
  EFI_STATUS          Status;

  Header = (XNU_PAYLOAD_HEADER *)(UINTN)XNU_PAYLOAD_BASE;

  if (Header->Magic != XNU_PAYLOAD_MAGIC) {
    DEBUG ((DEBUG_INFO, "XnuLoader: no payload at %p (magic %x)\n", (VOID *)Header, Header->Magic));
    return EFI_NOT_FOUND;
  }

  if ((Header->Size == 0) || (Header->Size > XNU_PAYLOAD_MAX_SIZE)) {
    DEBUG ((DEBUG_INFO, "XnuLoader: payload size %x out of range\n", Header->Size));
    return EFI_BAD_BUFFER_SIZE;
  }

  End = (UINT8 *)Header + sizeof (*Header) + Header->Size;

  Entry = (XNU_PAYLOAD_ENTRY *)(Header + 1);

  while ((UINT8 *)Entry + sizeof (*Entry) <= End) {
    if (Entry->Name[0] == '\0') {
      break;                                        // an empty name ends the list
    }

    if ((AsciiStriCmp (Entry->Name, "loader.efi") == 0) && (Entry->Size != 0)) {
      DEBUG ((DEBUG_INFO, "XnuLoader: starting loader.efi (%d bytes)\n", Entry->Size));

      //
      // LoadImage with a SourceBuffer relocates the application into memory it manages, so where
      // the shim left the payload does not have to be where the loader runs.
      //
      Status = gBS->LoadImage (
                      FALSE,                        // BootPolicy
                      gImageHandle,                 // parent
                      NULL,                         // no device path
                      (VOID *)((UINT8 *)Entry + sizeof (*Entry)),
                      Entry->Size,
                      &Image
                      );

      if (EFI_ERROR (Status)) {
        DEBUG ((DEBUG_INFO, "XnuLoader: LoadImage(loader.efi): %r\n", Status));
        return Status;
      }

      Status = gBS->StartImage (Image, NULL, NULL);

      // A UEFI application that exits returns here; one that keeps the machine does not.
      DEBUG ((DEBUG_INFO, "XnuLoader: loader.efi returned: %r\n", Status));
      return Status;
    }

    Entry = (XNU_PAYLOAD_ENTRY *)((UINT8 *)Entry + sizeof (*Entry) + ALIGN_VALUE (Entry->Size, 16));
  }

  DEBUG ((DEBUG_INFO, "XnuLoader: the payload has no loader.efi entry\n"));
  return EFI_NOT_FOUND;
}

VOID
XnuLoaderMain (
  VOID
  )
{
  //
  // Nothing else to boot: hand over to the XNU loader. A failure returns to the caller's
  // UnableToBoot path, which resets the phone back to Android -- the loader staying resident
  // (the payload's "usb" entry) is what a successful hand-over looks like.
  //
  XnuLoaderStartPayload ();
}
