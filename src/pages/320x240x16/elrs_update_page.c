#include "common.h"

#if HAS_ELRS_MODULE_UPDATE
#include "pages.h"
#include "config/model.h"
#include "config/tx.h"

static struct elrs_update_obj * const gui = &gui_objs.u.elrs_update;

static const char *update_button_text(guiObject_t *obj, const void *data)
{
    (void)obj;
    (void)data;
    return _tr("Module update");
}

static void start_update(guiObject_t *obj, const void *data)
{
    (void)data;
    CONFIG_SaveModelIfNeeded();
    CONFIG_SaveTxIfNeeded();

    GUI_ButtonEnable(obj, 0);
    GUI_CreateLabelBox(&gui->message, 15, 120, LCD_WIDTH - 30, 60,
                       &DEFAULT_FONT, NULL, NULL,
                       _tr("Please turn off the transmitter\nafter the module update is complete."));
    GUI_RefreshScreen();

    ELRS_UpdateRun();
}

void PAGE_ElrsUpdateInit(int page)
{
    (void)page;
    PAGE_SetModal(0);
    PAGE_ShowHeader(PAGE_GetName(PAGEID_ELRSUPDATE));
    GUI_CreateButtonPlateText(&gui->start, (LCD_WIDTH - 170) / 2, 68, 170, 30,
                              &BUTTON_FONT, update_button_text, start_update, NULL);
    GUI_SetSelected((guiObject_t *)&gui->start);
}
#endif
