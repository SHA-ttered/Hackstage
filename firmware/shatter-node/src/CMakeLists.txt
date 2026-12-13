idf_component_register(
    SRCS sniffer_main.c node_main.c node_ble.c node_io.c node_lcd.c
    REQUIRES bt nvs_flash esp_timer esp_driver_gpio esp_driver_ledc
)
