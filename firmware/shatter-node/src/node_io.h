#ifndef NODE_IO_H
#define NODE_IO_H

#include <stdbool.h>
#include <stdint.h>

#include "shatter_node_ctrl.h"

void node_io_init(void);
/* True while the button is held (active low). */
bool node_io_button_pressed(void);
void node_io_set_led(bool on);
/* Starts a beep pattern now (replaces one in progress). */
void node_io_beep(shatter_beep_t pattern, uint32_t now_ms);
/* Drives the buzzer for the running pattern; call every tick. */
void node_io_poll_buzzer(uint32_t now_ms);

#endif
