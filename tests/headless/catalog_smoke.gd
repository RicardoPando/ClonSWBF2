extends SceneTree

func _initialize() -> void:
	var f1: FactionData = DataCatalog.get_faction(1)
	var f2: FactionData = DataCatalog.get_faction(2)
	var c1: ClassData = DataCatalog.get_class_data(1)
	var c2: ClassData = DataCatalog.get_class_data(2)
	var c3: ClassData = DataCatalog.get_class_data(3)
	var c4: ClassData = DataCatalog.get_class_data(4)
	var w1: WeaponData = DataCatalog.get_weapon(1)
	print("f1=", f1.display_name, " hp_mod=", f1.hp_modifier, " classes=", f1.available_classes.size())
	print("f2=", f2.display_name, " speed_mod=", f2.speed_modifier, " classes=", f2.available_classes.size())
	for cd: ClassData in f1.available_classes:
		print("  f1 class: ", cd.class_id, " ", cd.display_name, " primary=", cd.primary_weapon.display_name if cd.primary_weapon != null else "NULL")
	print("c1=", c1.display_name, " jetpack=", c1.has_jetpack, " primary=", c1.primary_weapon.weapon_id)
	print("c2=", c2.display_name, " jetpack=", c2.has_jetpack, " hp=", c2.max_hp, " primary=", c2.primary_weapon.weapon_id)
	print("c3=", c3.display_name, " sprint=", c3.sprint_speed)
	print("c4=", c4.display_name, " stam=", c4.max_stamina, " primary=", c4.primary_weapon.weapon_id)
	print("w1=", w1.display_name, " mag=", w1.magazine_size)
	print("invalid faction 99 -> ", DataCatalog.get_faction(99))
	quit(0)
