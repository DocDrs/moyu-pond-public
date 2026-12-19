## One frame in flight. Only GPU readback runs on the game thread;
## the sender thread owns the copied CPU Image for encoding and transport.
class_name WallpaperFrameSender
extends RefCounted

var endpoint_key := ""
var next_frame_ms := 0
var _thread: Thread
var _mutex := Mutex.new()
var _running := false
var _ready_for_frame := false
var _queued_image: Image
var _error := ""
var _frames_sent := 0

var last_error: String:
	get:
		_mutex.lock()
		var value := _error
		_mutex.unlock()
		return value

var frames_sent: int:
	get:
		_mutex.lock()
		var value := _frames_sent
		_mutex.unlock()
		return value

func close() -> void:
	_mutex.lock()
	_running = false
	_mutex.unlock()
	if _thread != null and _thread.is_started(): _thread.wait_to_finish()
	_thread = null
	endpoint_key = ""
	_mutex.lock()
	_queued_image = null
	_ready_for_frame = false
	_error = ""
	_mutex.unlock()

func update(endpoint: Dictionary, viewport: Viewport, paused: bool) -> void:
	var port := int(endpoint.get("port", 0))
	var token := str(endpoint.get("token", ""))
	if port <= 0 or token.length() != 32:
		if _thread != null: close()
		return
	var key := "%d:%s" % [port, token]
	if key != endpoint_key:
		close()
		endpoint_key = key
		_mutex.lock()
		_running = true
		_frames_sent = 0
		_mutex.unlock()
		_thread = Thread.new()
		var err := _thread.start(_network_run.bind(port, token))
		if err != OK: _set_error("兼容显示发送线程启动失败：%d" % err)
		next_frame_ms = 0
	if paused or Time.get_ticks_msec() < next_frame_ms: return
	_mutex.lock()
	var capture := _ready_for_frame and _error.is_empty()
	if capture: _ready_for_frame = false
	_mutex.unlock()
	if not capture: return
	next_frame_ms = Time.get_ticks_msec() + 33
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		_set_error("兼容显示无法读取池塘帧")
		return
	_mutex.lock()
	_queued_image = image
	_mutex.unlock()

func _set_error(message: String) -> void:
	_mutex.lock()
	_error = message
	_mutex.unlock()

func _network_run(port: int, token: String) -> void:
	var socket := StreamPeerTCP.new()
	var err := socket.connect_to_host("127.0.0.1", port)
	if err != OK:
		_set_error("兼容显示连接失败：%d" % err)
		return
	var started := Time.get_ticks_msec()
	var packet := token.to_ascii_buffer()
	var offset := 0
	var waiting_ack := false
	var no_delay := false
	while true:
		_mutex.lock()
		var running := _running
		_mutex.unlock()
		if not running: break
		socket.poll()
		var state := socket.get_status()
		if state == StreamPeerTCP.STATUS_CONNECTING:
			if Time.get_ticks_msec() - started > 5000:
				_set_error("兼容显示连接超时")
				break
			OS.delay_msec(1)
			continue
		if state != StreamPeerTCP.STATUS_CONNECTED:
			_set_error("兼容显示连接中断")
			break
		if not no_delay:
			socket.set_no_delay(true)
			no_delay = true
		if waiting_ack:
			if socket.get_available_bytes() == 0:
				OS.delay_msec(1)
				continue
			var ack := socket.get_data(1)
			if int(ack[0]) != OK or ack[1][0] != 1:
				_set_error("兼容显示帧确认失败")
				break
			waiting_ack = false
			_mutex.lock()
			_frames_sent += 1
			_ready_for_frame = true
			_mutex.unlock()
		if packet.is_empty():
			_mutex.lock()
			var image := _queued_image
			_queued_image = null
			_mutex.unlock()
			if image == null:
				OS.delay_msec(1)
				continue
			# This Image is a private CPU copy; no viewport/texture/render API is
			# called from the worker. The main thread no longer accesses it.
			if image.get_width() > 1920 or image.get_height() > 1080:
				var ratio := minf(1920.0 / image.get_width(), 1080.0 / image.get_height())
				image.resize(maxi(1, roundi(image.get_width() * ratio)), maxi(1, roundi(image.get_height() * ratio)), Image.INTERPOLATE_BILINEAR)
			var encoded := image.save_jpg_to_buffer(0.94)
			packet.resize(12)
			packet.encode_u32(0, image.get_width())
			packet.encode_u32(4, image.get_height())
			packet.encode_u32(8, encoded.size())
			packet.append_array(encoded)
		var end := mini(offset + 524288, packet.size())
		var sent := socket.put_partial_data(packet.slice(offset, end))
		if int(sent[0]) != OK:
			_set_error("兼容显示帧发送失败：%d" % int(sent[0]))
			break
		if int(sent[1]) <= 0:
			OS.delay_msec(1)
			continue
		offset += int(sent[1])
		if offset == packet.size():
			waiting_ack = packet.size() > 32
			packet = PackedByteArray()
			offset = 0
			if not waiting_ack:
				_mutex.lock()
				_ready_for_frame = true
				_mutex.unlock()
	socket.disconnect_from_host()
