#include "common.h"

#if HAS_ELRS_MODULE_UPDATE
#include <libopencm3/stm32/usart.h>
#include <libopencm3/usb/cdc.h>
#include <libopencm3/usb/usbd.h>

#include "devo_usb.h"
#include "protocol/interface.h"

#define CDC_PACKET_SIZE 64
#define CDC_DATA_OUT 0x02
#define CDC_DATA_IN 0x81
#define CDC_NOTIFY_IN 0x83
#define CDC_GET_LINE_CODING 0x21
#define DEFAULT_BAUD 115200

static const struct usb_device_descriptor device_descriptor = {
    .bLength = USB_DT_DEVICE_SIZE,
    .bDescriptorType = USB_DT_DEVICE,
    .bcdUSB = 0x0200,
    .bDeviceClass = USB_CLASS_CDC,
    .bDeviceSubClass = USB_CDC_SUBCLASS_ACM,
    .bMaxPacketSize0 = CDC_PACKET_SIZE,
    .idVendor = 0x0483,
    .idProduct = 0x5740,
    .bcdDevice = 0x0200,
    .iManufacturer = 1,
    .iProduct = 2,
    .bNumConfigurations = 1,
};

static const char * const cdc_strings[] = {
    USB_Product_Name,
    "Devo8 ELRS Update",
};

static const struct {
    struct usb_cdc_header_descriptor header;
    struct usb_cdc_call_management_descriptor call_management;
    struct usb_cdc_acm_descriptor acm;
    struct usb_cdc_union_descriptor association;
} __attribute__((packed)) cdc_functions = {
    .header = {sizeof(struct usb_cdc_header_descriptor), CS_INTERFACE, USB_CDC_TYPE_HEADER, 0x0110},
    .call_management = {sizeof(struct usb_cdc_call_management_descriptor), CS_INTERFACE,
                        USB_CDC_TYPE_CALL_MANAGEMENT, 0, 1},
    .acm = {sizeof(struct usb_cdc_acm_descriptor), CS_INTERFACE, USB_CDC_TYPE_ACM, 2},
    .association = {sizeof(struct usb_cdc_union_descriptor), CS_INTERFACE, USB_CDC_TYPE_UNION, 0, 1},
};

static const struct usb_endpoint_descriptor notify_endpoint = {
    .bLength = USB_DT_ENDPOINT_SIZE,
    .bDescriptorType = USB_DT_ENDPOINT,
    .bEndpointAddress = CDC_NOTIFY_IN,
    .bmAttributes = USB_ENDPOINT_ATTR_INTERRUPT,
    .wMaxPacketSize = 16,
    .bInterval = 16,
};

static const struct usb_endpoint_descriptor data_endpoints[] = {{
    .bLength = USB_DT_ENDPOINT_SIZE,
    .bDescriptorType = USB_DT_ENDPOINT,
    .bEndpointAddress = CDC_DATA_OUT,
    .bmAttributes = USB_ENDPOINT_ATTR_BULK,
    .wMaxPacketSize = CDC_PACKET_SIZE,
}, {
    .bLength = USB_DT_ENDPOINT_SIZE,
    .bDescriptorType = USB_DT_ENDPOINT,
    .bEndpointAddress = CDC_DATA_IN,
    .bmAttributes = USB_ENDPOINT_ATTR_BULK,
    .wMaxPacketSize = CDC_PACKET_SIZE,
}};

static const struct usb_interface_descriptor interfaces[] = {{
    .bLength = USB_DT_INTERFACE_SIZE,
    .bDescriptorType = USB_DT_INTERFACE,
    .bInterfaceNumber = 0,
    .bNumEndpoints = 1,
    .bInterfaceClass = USB_CLASS_CDC,
    .bInterfaceSubClass = USB_CDC_SUBCLASS_ACM,
    .bInterfaceProtocol = USB_CDC_PROTOCOL_NONE,
    .endpoint = &notify_endpoint,
    .extra = &cdc_functions,
    .extralen = sizeof(cdc_functions),
}, {
    .bLength = USB_DT_INTERFACE_SIZE,
    .bDescriptorType = USB_DT_INTERFACE,
    .bInterfaceNumber = 1,
    .bNumEndpoints = 2,
    .bInterfaceClass = USB_CLASS_DATA,
    .endpoint = data_endpoints,
}};

static const struct usb_interface cdc_interfaces[] = {
    {.num_altsetting = 1, .altsetting = &interfaces[0]},
    {.num_altsetting = 1, .altsetting = &interfaces[1]},
};

static const struct usb_config_descriptor cdc_configuration = {
    .bLength = USB_DT_CONFIGURATION_SIZE,
    .bDescriptorType = USB_DT_CONFIGURATION,
    .bNumInterfaces = 2,
    .bConfigurationValue = 1,
    .bmAttributes = 0xC0,
    .bMaxPower = 0x32,
    .interface = cdc_interfaces,
};

static struct usb_cdc_line_coding line_coding = {DEFAULT_BAUD, USB_CDC_1_STOP_BITS, USB_CDC_NO_PARITY, 8};
static u32 uart_baud;
static u8 host_packet[CDC_PACKET_SIZE] __attribute__((aligned(2)));
static u16 host_length;
static u16 host_offset;
static bool configured;
static bool out_paused;
static bool in_ready;
static bool in_needs_terminator;

// A USART interrupt produces data and the USB poll loop consumes it.
static u8 module_rx[1024];
static u16 module_head;
static u16 module_tail;

static void receive_uart(u8 byte, u8 status)
{
    (void)status;
    u16 head = __atomic_load_n(&module_head, __ATOMIC_RELAXED);
    u16 tail = __atomic_load_n(&module_tail, __ATOMIC_ACQUIRE);
    if ((u16)(head - tail) < sizeof(module_rx)) {
        module_rx[head % sizeof(module_rx)] = byte;
        __atomic_store_n(&module_head, head + 1, __ATOMIC_RELEASE);
    }
}

static void discard_usb_session(void)
{
    configured = false;
    host_length = 0;
    host_offset = 0;
    out_paused = false;
    in_ready = true;
    in_needs_terminator = false;
    u16 head = __atomic_load_n(&module_head, __ATOMIC_ACQUIRE);
    __atomic_store_n(&module_tail, head, __ATOMIC_RELEASE);
}

static void receive_usb(usbd_device *dev, u8 ep)
{
    // The STM32 normally rearms this endpoint on read. Hold it at NAK
    // until the UART has drained this packet.
    usbd_ep_nak_set(dev, ep, 1);
    out_paused = true;
    host_length = usbd_ep_read_packet(dev, ep, host_packet, sizeof(host_packet));
    host_offset = 0;
}

static void usb_tx_complete(usbd_device *dev, u8 ep)
{
    (void)dev;
    (void)ep;
    in_ready = true;
}

static enum usbd_request_return_codes cdc_control(usbd_device *dev, struct usb_setup_data *req,
                                                 u8 **buf, u16 *len,
                                                 usbd_control_complete_callback *complete)
{
    (void)complete;
    if (req->wIndex != 0)
        return USBD_REQ_NOTSUPP;

    switch (req->bRequest) {
    case USB_CDC_REQ_SET_LINE_CODING: {
        struct usb_cdc_line_coding requested;
        if (*len != sizeof(requested))
            return USBD_REQ_NOTSUPP;
        memcpy(&requested, *buf, sizeof(requested));
        if (requested.dwDTERate < 1200 || requested.dwDTERate > 4500000
            || requested.bDataBits != 8 || requested.bParityType != USB_CDC_NO_PARITY
            || requested.bCharFormat != USB_CDC_1_STOP_BITS)
            return USBD_REQ_NOTSUPP;
        line_coding = requested;
        usbd_ep_nak_set(dev, CDC_DATA_OUT, 1);
        out_paused = true;
        return USBD_REQ_HANDLED;
    }
    case CDC_GET_LINE_CODING:
        *buf = (u8 *)&line_coding;
        if (*len > sizeof(line_coding))
            *len = sizeof(line_coding);
        return USBD_REQ_HANDLED;
    case USB_CDC_REQ_SET_CONTROL_LINE_STATE:
        // The two-wire module connection has no DTR/RTS signals.
        return USBD_REQ_HANDLED;
    default:
        return USBD_REQ_NOTSUPP;
    }
}

static void set_configuration(usbd_device *dev, u16 configuration)
{
    discard_usb_session();
    if (!configuration)
        return;

    usbd_ep_setup(dev, CDC_DATA_OUT, USB_ENDPOINT_ATTR_BULK, CDC_PACKET_SIZE, receive_usb);
    usbd_ep_setup(dev, CDC_DATA_IN, USB_ENDPOINT_ATTR_BULK, CDC_PACKET_SIZE, usb_tx_complete);
    usbd_ep_setup(dev, CDC_NOTIFY_IN, USB_ENDPOINT_ATTR_INTERRUPT, 16, NULL);
    usbd_ep_nak_set(dev, CDC_DATA_OUT, 0);
    usbd_register_control_callback(dev, USB_REQ_TYPE_CLASS | USB_REQ_TYPE_INTERFACE,
                                   USB_REQ_TYPE_TYPE | USB_REQ_TYPE_RECIPIENT, cdc_control);
    configured = true;
}

static void send_to_uart(void)
{
    if (host_offset < host_length) {
        if (usart_get_flag(UART_CFG.uart, USART_SR_TXE))
            usart_send(UART_CFG.uart, host_packet[host_offset++]);
        return;
    }

    if (out_paused && usart_get_flag(UART_CFG.uart, USART_SR_TC)) {
        if (uart_baud != line_coding.dwDTERate) {
            uart_baud = line_coding.dwDTERate;
            UART_SetDataRate(uart_baud);
        }
        usbd_ep_nak_set(usbd_dev, CDC_DATA_OUT, 0);
        out_paused = false;
    }
}

static void send_to_usb(void)
{
    if (!in_ready)
        return;

    u16 tail = __atomic_load_n(&module_tail, __ATOMIC_RELAXED);
    u16 head = __atomic_load_n(&module_head, __ATOMIC_ACQUIRE);
    unsigned start = tail % sizeof(module_rx);
    unsigned length = (u16)(head - tail);
    if (length > sizeof(module_rx) - start)
        length = sizeof(module_rx) - start;
    if (length > CDC_PACKET_SIZE)
        length = CDC_PACKET_SIZE;

    if (length || in_needs_terminator) {
        // The USB PMA driver reads halfwords, including padding for odd lengths.
        u8 packet[CDC_PACKET_SIZE] __attribute__((aligned(2)));
        memcpy(packet, &module_rx[start], length);
        if (length & 1)
            packet[length] = 0;
        usbd_ep_write_packet(usbd_dev, CDC_DATA_IN, packet, length);
        __atomic_store_n(&module_tail, tail + length, __ATOMIC_RELEASE);
        in_ready = false;
        in_needs_terminator = length == CDC_PACKET_SIZE;
    }
}

void ELRS_UpdateRun(void)
{
    PROTOCOL_DeInit();
    PPMin_Stop();
    UART_Stop();
    UART_Initialize();
    uart_baud = DEFAULT_BAUD;
    UART_StartReceive(receive_uart);

    // Re-enumerate under the CDC product ID and poll USB only in this loop.
    USB_Disable();
    _msleep(100);
    USB_Enable(0);
    usbd_dev = usbd_init(&st_usbfs_v1_usb_driver, &device_descriptor, &cdc_configuration,
                         cdc_strings, sizeof(cdc_strings) / sizeof(cdc_strings[0]),
                         usbd_control_buffer, sizeof(usbd_control_buffer));
    discard_usb_session();
    usbd_register_reset_callback(usbd_dev, discard_usb_session);
    usbd_register_set_config_callback(usbd_dev, set_configuration);

    u32 last_check = CLOCK_getms();
    for (;;) {
        usbd_poll(usbd_dev);
        if (configured) {
            send_to_uart();
            send_to_usb();
        }

        u32 now = CLOCK_getms();
        if (now - last_check >= 10) {
            last_check = now;
            CLOCK_ResetWatchdog();
            if (PWR_CheckPowerSwitch())
                break;
        }
    }

    USB_Disable();
    UART_Stop();
    PWR_Shutdown();
}
#endif
